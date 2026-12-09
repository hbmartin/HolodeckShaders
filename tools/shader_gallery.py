"""Render reviewed gallery stills and build a static site from the indexed library."""

import argparse
from array import array
import codecs
from contextlib import contextmanager, ExitStack, nullcontext, suppress
import errno
import fcntl
import functools
import hashlib
import html
import inspect
import io
import json
import os
from pathlib import Path
import re
import reprlib
from secrets import token_hex
import selectors
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import termios
import threading
from time import monotonic
import types
import weakref


REPOSITORY = "https://github.com/hbmartin/HolodeckShaders"
WIDTH, HEIGHT = 960, 540
DEFAULT_TIME = 3
MAX_METAL_TIME = 3.4028234663852886e38
STEP_SUMMARY_LIMIT = 1024 * 1024
CHECKER_SUMMARY_LIMIT = 2 * 1024
CHECKER_SUMMARY_HEAD = 512
CHECKER_TIMEOUT = 30
NATIVE_STDOUT_CHUNK_SIZE = 64 * 1024
# Seconds render allows for warning output when stopping.
STOP_WARNING_TIMEOUT = 1
# Seconds between checks for a held stop signal while render waits for warning output.
STOP_WARNING_POLL = 0.05
WARNING_PREFIX = "shader gallery warning: "
PREVIEW_DIRECTORY = Path("gallery/previews")
PROVENANCE_PATH = PREVIEW_DIRECTORY.parent / "preview-provenance.json"
RENDER_LOCK_PATH = PREVIEW_DIRECTORY.parent / ".render.lock"
RENDER_LOCK_RESTORE_INSTRUCTIONS = (
    "Wait for all gallery renders to exit, restore it from the checkout, then render again"
)
# Signals that would stop render between installing stills and recording them in provenance.
TERMINATION_SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
DIRECTORY_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
DUPLICATE_TIMESTAMP = object()
# An argument that a signal handler deleted before it raised.
UNBOUND = object()
# A partial argument that the next call fills, from Python 3.14.
PARTIAL_PLACEHOLDER = getattr(functools, "Placeholder", object())
PARTIAL_GET = inspect.getattr_static(functools.partial, "__get__", None)
# The most exception links and handler wrappers render follows when it looks for a handler exception.
INSPECTION_LIMIT = 64
SHADER_ID_PATTERN = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")
KEY_REPR = reprlib.Repr()
KEY_REPR.maxstring = 120


@contextmanager
def open_input_directory(root, path):
    if path.is_absolute() or ".." in path.parts:
        raise OSError(f"{path}: expected a checkout-relative directory")
    descriptor = os.open(root, DIRECTORY_FLAGS)
    try:
        for part in path.parts:
            child = os.open(part, DIRECTORY_FLAGS, dir_fd=descriptor)
            os.close(descriptor)
            descriptor = child
        yield descriptor
    finally:
        os.close(descriptor)


@contextmanager
def open_regular_input(directory, name):
    descriptor = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    try:
        if not stat.S_ISREG(os.fstat(descriptor).st_mode):
            raise OSError(f"{name!r}: expected a regular file")
        os.set_blocking(descriptor, True)
        with os.fdopen(descriptor, "rb", closefd=False) as source:
            yield source
    finally:
        os.close(descriptor)


@contextmanager
def file_io(path):
    try:
        yield
    except OSError as error:
        if error.errno is None:
            raise OSError(f"{path}: {error}") from error
        raise OSError(error.errno, error.strerror or str(error), str(path)) from error


@contextmanager
def close_output(target, path):
    try:
        yield
    except BaseException:
        with suppress(OSError):
            target.close()
        raise
    else:
        with file_io(path):
            target.close()


def require_render_signal_context():
    if threading.current_thread() is not threading.main_thread():
        raise ValueError("render must run in the main thread so it can defer stop signals during publication")
    if not in_main_interpreter():
        raise ValueError("render must run in the main interpreter so it can defer stop signals during publication")


def in_main_interpreter():
    try:
        from concurrent import interpreters
    except ImportError:
        pass
    else:
        return interpreters.get_current().id == interpreters.get_main().id
    # Earlier versions have only private modules: _interpreters in 3.13 and _xxsubinterpreters before it.
    try:
        import _interpreters as interpreters
    except ImportError:
        try:
            import _xxsubinterpreters as interpreters
        except ImportError:
            # Render cannot tell. A subinterpreter then fails when publication installs signal handlers.
            return True
    return interpreters.get_current() == interpreters.get_main()


@contextmanager
def defer_render_signals(pending, warnings, warning_output, *, cli):
    """Hold stop signals from start() until exit, then report warnings and deliver the held signals."""
    dispositions = {}
    previous_mask = None
    delivered = False
    held = {}
    late = {}
    replaying_callables = None
    collecting_late = True

    def remember(signum, frame):
        callable_arrival = replaying_callables is not None and signum in replaying_callables
        if delivered or (callable_arrival and not collecting_late):
            # Render could not put the original handler back. Act on the signal as that handler would.
            forward_render_signal(signum, frame, dispositions[signum])
            return
        if callable_arrival:
            late.setdefault(signum, frame)
        elif replaying_callables is None:
            held.setdefault(signum, frame)
        pending.setdefault(signum, frame)

    def begin_replay(handlers):
        nonlocal replaying_callables
        replaying_callables = handlers

    def forward_later_stops():
        nonlocal collecting_late
        collecting_late = False

    def finish_replay(handlers):
        with ExitStack() as replay:
            # Drain arrivals caught just before switching the remaining collectors to forwarding.
            replay.callback(replay_render_handlers, late, handlers)
            replay.callback(forward_later_stops)
            replay.callback(replay_render_handlers, late, handlers)
            # Keep held stops ahead of late arrivals even if the first call is interrupted on entry.
            replay.callback(replay_render_handlers, held, handlers)
            # Setup may have been interrupted before new arrivals were routed to the late queue.
            begin_replay(handlers)
            replay_render_handlers(held, handlers)

    def start():
        nonlocal previous_mask
        # Read the mask before changing it. Blocking can run a pending handler that raises after the change.
        previous_mask = signal.pthread_sigmask(signal.SIG_BLOCK, [])
        # A process-wide handler also catches signals delivered to another thread.
        for signum in TERMINATION_SIGNALS:
            previous = signal.getsignal(signum)
            if previous is None or previous == signal.SIG_IGN:
                continue
            try:
                signal.signal(signum, remember)
            finally:
                # An interrupted setter may leave the previous handler in place.
                if signal.getsignal(signum) is remember:
                    dispositions[signum] = previous
        # Python does not retry every filesystem call that a stop signal could interrupt.
        signal.pthread_sigmask(signal.SIG_BLOCK, dispositions)

    try:
        yield start
    finally:
        deadline = None
        reported = False
        try:
            try:
                if previous_mask is not None:
                    # Collect any signals pending in the kernel, and keep collecting during warning output.
                    signal.pthread_sigmask(signal.SIG_SETMASK, previous_mask)
            except BaseException:
                # A caller's handler can interrupt us without adding a signal to pending.
                deadline = monotonic() + STOP_WARNING_TIMEOUT
                raise
            finally:
                if dispositions or deadline is not None:
                    reported = report_publication_warnings(warnings, pending, warning_output, deadline=deadline)
        finally:
            try:
                deliver_render_signals(pending, dispositions, begin_replay, finish_replay, cli=cli)
            finally:
                delivered = True
        # A stop's handler has returned, and the caller may be waiting to act on it. Write only
        # where a full reader cannot block the write.
        if not reported and (not pending or output_cannot_block(sys.stderr)):
            write_warnings_directly(warnings)


def deliver_render_signals(pending, dispositions, begin_replay, finish_replay, *, cli):
    cli_sigint = cli and dispositions.get(signal.SIGINT) is signal.default_int_handler
    fatal = {signum for signum, handler in dispositions.items() if handler == signal.SIG_DFL}
    if cli_sigint:
        fatal.add(signal.SIGINT)
    callables = {signum: handler for signum, handler in dispositions.items() if signum not in fatal}

    # Replay every callable handler, even when one raises. A fatal default must run last.
    with ExitStack() as delivery:
        delivery.callback(deliver_fatal_render_signal, pending, fatal, cli_sigint=cli_sigint)
        delivery.callback(finish_replay, callables)
        with ExitStack() as restore:
            for signum, handler in callables.items():
                restore.callback(set_signal_handler, signum, handler)
            begin_replay(callables)


def replay_render_handlers(queue, handlers):
    """Run and remove each queued handler in arrival order, even when a handler or a new stop raises."""
    try:
        while queue:
            signum = next(iter(queue))
            # Removed before the call, so a handler that raises does not run again.
            if signum in handlers:
                handlers[signum](signum, queue.pop(signum))
            else:
                queue.pop(signum)
    finally:
        if queue:
            replay_render_handlers(queue, handlers)


def deliver_fatal_render_signal(pending, fatal, *, cli_sigint):
    if not fatal:
        return
    previous_mask = None
    try:
        try:
            # Read the mask before changing it. Blocking can run a pending handler that raises after the change.
            previous_mask = signal.pthread_sigmask(signal.SIG_BLOCK, [])
            # Any fatal signal queued on this thread during the handoff takes effect when unmasked.
            signal.pthread_sigmask(signal.SIG_BLOCK, fatal)
        finally:
            # Reset every fatal signal and act on a held one, even when a pending Python handler raises.
            with ExitStack() as handoff:
                # Registered first, so it runs after the resets.
                handoff.callback(raise_held_fatal_signal, pending, fatal)
                for signum in TERMINATION_SIGNALS:
                    if signum in fatal:
                        # CLI SIGINT goes straight from the collector to native termination, without a traceback.
                        handoff.callback(set_signal_handler, signum, signal.SIG_DFL)
    finally:
        try:
            if previous_mask is not None:
                signal.pthread_sigmask(signal.SIG_SETMASK, previous_mask)
        finally:
            if cli_sigint:
                set_signal_handler(signal.SIGINT, signal.default_int_handler)


def raise_held_fatal_signal(pending, fatal):
    # A failed reset leaves render's collector in place, so act on a held signal whose reset worked.
    signum = next(
        (signum for signum in pending if signum in fatal and signal.getsignal(signum) == signal.SIG_DFL), None,
    )
    if signum is not None:
        # Deliver on this thread before restoring Python's SIGINT handler. A process-directed
        # signal could reach another thread after the restore.
        raise_default_signal(signum)


def raise_default_signal(signum):
    signal.raise_signal(signum)
    # The mask render started with may also block it.
    signal.pthread_sigmask(signal.SIG_UNBLOCK, {signum})


def terminate_by_signal(signum):
    """End the process with the default action of signum."""
    try:
        set_signal_handler(signum, signal.SIG_DFL)
    finally:
        # A pending handler can raise after the reset took effect.
        if signal.getsignal(signum) == signal.SIG_DFL:
            raise_default_signal(signum)


def forward_render_signal(signum, frame, disposition):
    if disposition == signal.SIG_DFL:
        terminate_by_signal(signum)
    else:
        disposition(signum, frame)


def set_signal_handler(signum, handler):
    """Retry a setter interrupted by a handler, then propagate the first error."""
    first_error = None
    for _ in range(3):
        try:
            signal.signal(signum, handler)
        except BaseException as error:
            # A pending handler can raise any exception before signal.signal changes the disposition.
            if first_error is None:
                first_error = error
        else:
            break
    if first_error is not None:
        raise first_error


def in_memory_stream(stream):
    # A detached or uninitialized wrapper raises ValueError when its buffer is read.
    with suppress(ValueError):
        return (
            (isinstance(stream, io.StringIO) and stream.write == io.StringIO.write.__get__(stream))
            or (uses_text_wrapper_write(stream) and type(io.TextIOWrapper.buffer.__get__(stream)) is io.BytesIO)
        )
    return False


def output_cannot_block(stream):
    """Whether the stream writes directly to memory or a regular file."""
    if in_memory_stream(stream):
        return True
    # A wrapper can expose a regular file's descriptor while also writing somewhere else.
    if type(stream) is not io.TextIOWrapper or stream.write != io.TextIOWrapper.write.__get__(stream):
        return False
    try:
        buffer = stream.buffer
    except ValueError:
        # A detached or uninitialized wrapper has no buffer to check.
        return False
    buffer_type = type(buffer)
    if buffer_type not in (io.FileIO, io.BufferedWriter, io.BufferedRandom):
        return False
    if buffer.write != buffer_type.write.__get__(buffer) or buffer.flush != buffer_type.flush.__get__(buffer):
        return False
    raw = buffer if buffer_type is io.FileIO else buffer.raw
    if type(raw) is io.FileIO and raw.write == io.FileIO.write.__get__(raw):
        with suppress(OSError, ValueError):
            return stat.S_ISREG(os.fstat(io.FileIO.fileno(raw)).st_mode)
    return False


def prepare_publication_stderr():
    stderr = sys.stderr
    if in_memory_stream(stderr):
        return stderr, None, True
    with suppress(AttributeError, OSError, ValueError):
        descriptor = stderr.fileno()
        if isinstance(descriptor, int) and descriptor >= 0:
            encoding = getattr(stderr, "encoding", None) or "utf-8"
            # Keep buffered diagnostics ahead of subprocess output while stops are still interruptible.
            # The subprocess writes to the descriptor, so it does not need this flush to succeed.
            with suppress(OSError, ValueError):
                stderr.flush()
            return stderr, (descriptor, encoding), False
    return stderr, None, False


def report_publication_warnings(warnings, pending, warning_output, *, deadline):
    """Report what we can while deferring signals. Return False if direct fallback is needed."""
    if not warnings or sys.stderr is None:
        return True
    stderr, writer_target, in_memory = warning_output
    if sys.stderr is not stderr:
        return False
    if in_memory:
        write_warnings_directly(warnings)
        return True
    if writer_target is None:
        return False
    return write_warnings_in_child(*writer_target, warnings, pending, deadline=deadline)


def write_warnings_directly(warnings):
    for message in warnings:
        warn_quietly(message)


def write_warnings_in_child(descriptor, encoding, warnings, pending, *, deadline):
    """Write through a child that render can stop waiting for. Return False if none started."""
    # A shared pipe can fill after it reports readiness. Only the child can block on stderr.
    # So render does not flush sys.stderr here. prepare_publication_stderr flushed it before the lock,
    # and text buffered since then can follow these warnings.
    if pending and deadline is None:
        deadline = monotonic() + STOP_WARNING_TIMEOUT
    try:
        data = "".join(f"{WARNING_PREFIX}{message}\n" for message in warnings).encode(
            encoding, errors="backslashreplace",
        )
    except LookupError:
        return False
    copy_warnings = (
        "import shutil, sys\n"
        "shutil.copyfileobj(sys.stdin.buffer, sys.stdout.buffer)\n"
        "sys.stdout.buffer.flush()"
    )
    try:
        writer = subprocess.Popen(
            [sys.executable, "-I", "-B", "-c", copy_warnings],
            stdin=subprocess.PIPE, stdout=descriptor, stderr=subprocess.DEVNULL,
            start_new_session=True, bufsize=0,
        )
    except (OSError, ValueError):
        return False

    data_to_send = data
    try:
        with suppress(OSError, ValueError):
            while True:
                if pending and deadline is None:
                    deadline = monotonic() + STOP_WARNING_TIMEOUT
                timeout = STOP_WARNING_POLL if deadline is None else max(0, deadline - monotonic())
                try:
                    writer.communicate(data_to_send, timeout=timeout)
                    break
                except subprocess.TimeoutExpired:
                    if deadline is not None and monotonic() >= deadline:
                        # A killed child can leave a line unfinished. Ending it could block on the same pipe.
                        break
                # A repeated call must not send input again.
                data_to_send = None
    finally:
        with suppress(OSError):
            if writer.poll() is None:
                writer.kill()
        with suppress(OSError):
            writer.stdin.close()
        if writer.poll() is None:
            # A stuck kernel write can outlive SIGKILL. Reap the child off the shutdown path.
            with suppress(RuntimeError):
                threading.Thread(target=writer.wait, daemon=True).start()
    return True


def warn_quietly(message):
    # A failed diagnostic write must not change the outcome of a render.
    if sys.stderr is not None:
        with suppress(OSError, ValueError):
            warn(message)


def installed_signal_handlers():
    """Return the handlers installed now, without reading their attributes."""
    return {signum: signal.getsignal(signum) for signum in signal.valid_signals()}


def static_attribute(value, name):
    """Read an attribute without running Python code that the value or its type defines."""
    attribute = inspect.getattr_static(value, name, None)
    if type(attribute) not in (types.MemberDescriptorType, types.GetSetDescriptorType):
        return attribute
    # A slot or C getter holds the value, as for staticmethod.__wrapped__ or a C wrapper's __wrapped__.
    try:
        return attribute.__get__(value, type(value))
    except Exception as error:
        # An empty slot raises AttributeError. A Python handler interrupting this read leaves another frame.
        if error.__traceback__.tb_next is not None:
            raise
        return None


def binds_as_method(call):
    """Whether a __call__ found on a class receives the instance before the call's arguments."""
    get = inspect.getattr_static(type(call), "__get__", None)
    if get is None:
        return False
    # functools.partial binds as a method from Python 3.14. Its earlier __get__ returns the partial itself.
    return get is not PARTIAL_GET or sys.version_info >= (3, 14)


def receiver_bindings(receiver, bindings):
    """Return the receiver positions when the call prepends another receiver."""
    return ((0, receiver), *((position + 1, value) for position, value in bindings))


def partial_bindings(callback, bindings):
    """Map receiver positions through a partial's stored positional arguments."""
    if not bindings:
        return bindings
    arguments = functools.partial.args.__get__(callback)
    holes = [position for position, value in enumerate(arguments) if value is PARTIAL_PLACEHOLDER]

    def position_in_function(position):
        # The call's first arguments fill any placeholders, and the rest follow the stored arguments.
        return holes[position] if position < len(holes) else len(arguments) + position - len(holes)

    return tuple((position_in_function(position), value) for position, value in bindings)


def callable_functions(callables):
    """Yield the Python functions a callable can run, with (position, receiver) bindings."""
    pending = [(callback, ()) for callback in callables if callable(callback)]
    seen = {}
    while pending and len(seen) < INSPECTION_LIMIT:
        callback, bindings = pending.pop()
        key = (id(callback), tuple((position, id(value)) for position, value in bindings))
        if key in seen:
            continue
        # Keep the objects alive so their ids are not reused while the walk continues.
        seen[key] = (callback, bindings)
        callback_type = type(callback)
        if issubclass(callback_type, functools.partial):
            pending.append((functools.partial.func.__get__(callback), partial_bindings(callback, bindings)))
            continue
        if callback_type is types.MethodType:
            pending.append((callback.__func__, receiver_bindings(callback.__self__, bindings)))
            continue
        if callback_type is types.FunctionType:
            yield callback, bindings
        else:
            call = inspect.getattr_static(callback_type, "__call__", None)
            if type(call) is staticmethod:
                pending.append((call.__func__, bindings))
            elif type(call) is classmethod:
                pending.append((call.__func__, receiver_bindings(callback_type, bindings)))
            elif callable(call) and type(call) not in (types.MethodDescriptorType, types.WrapperDescriptorType):
                # A Python __call__ can itself be a descriptor, such as an lru_cache wrapper or a partial.
                if binds_as_method(call):
                    pending.append((call, receiver_bindings(callback, bindings)))
                else:
                    pending.append((call, bindings))
        # A wrapper without a Python frame of its own, such as a staticmethod object, still names its function.
        wrapped = static_attribute(callback, "__wrapped__")
        if callable(wrapped):
            pending.append((wrapped, bindings))


def matches_callable_frame(frame, arguments, function, bindings):
    """Whether the frame runs the callable's function with compatible receivers and closure."""
    code = function.__code__
    if frame.f_code is not code or frame.f_globals is not function.__globals__:
        return False
    for position, receiver in bindings:
        current = arguments[position] if position < len(arguments) else UNBOUND
        if current is not UNBOUND and current is not receiver:
            return False
    # Different invocations of the same decorator can produce functions with identical code.
    local_values = frame.f_locals
    for name, cell in zip(code.co_freevars, function.__closure__ or ()):
        if name not in local_values:
            return False
        try:
            value = cell.cell_contents
        except ValueError as error:
            # A cell may be empty. A Python handler interrupting this access leaves another frame.
            if error.__traceback__.tb_next is not None:
                raise
            return False
        if local_values[name] is not value:
            return False
    return True


def exception_chain(error):
    """Yield the error and the exceptions it carries as its cause or context."""
    pending = [error]
    seen = {}
    while pending and len(seen) < INSPECTION_LIMIT:
        exception = pending.pop()
        if exception is None or id(exception) in seen:
            continue
        seen[id(exception)] = exception
        yield exception
        pending.extend((BaseException.__context__.__get__(exception), BaseException.__cause__.__get__(exception)))


def runs_within(frame, ancestors):
    """Whether a frame reaches a known caller through live frame links."""
    while frame is not None:
        if frame in ancestors:
            return True
        frame = frame.f_back
    return False


def tracebacks_in_call(error, earlier, forwarding_frame):
    """Yield traceback suffixes that reach the failing I/O call."""
    call_frames = {forwarding_frame}
    pending = []
    for exception in exception_chain(error):
        traceback = BaseException.__traceback__.__get__(exception)
        _, end = earlier.get(id(exception), (None, None))
        # A previously linked exception can still gain new frames when it is raised again.
        if traceback is not None and traceback is not end:
            pending.append((traceback, end))
    while pending:
        unrelated = []
        for traceback, end in pending:
            current = traceback
            while current is not None and current is not end and not runs_within(current.tb_frame, call_frames):
                current = current.tb_next
            if current is None or current is end:
                unrelated.append((traceback, end))
                continue
            frames = []
            while current is not None and current is not end:
                frames.append(current.tb_frame)
                current = current.tb_next
            # Unwound generators lose f_back, but keep their position in the traceback.
            call_frames.update(frames)
            yield frames
        if len(unrelated) == len(pending):
            break
        pending = unrelated


def positional_arguments(frame):
    """Return the frame's positional arguments as they are now, with UNBOUND for deleted ones."""
    code = frame.f_code
    arguments = frame.f_locals
    values = [arguments.get(name, UNBOUND) for name in code.co_varnames[:code.co_argcount]]
    if code.co_flags & inspect.CO_VARARGS:
        varargs = arguments.get(code.co_varnames[code.co_argcount + code.co_kwonlyargcount], UNBOUND)
        if type(varargs) is tuple:
            values.extend(varargs)
        elif varargs is UNBOUND:
            values.append(UNBOUND)
    return values


def signal_arguments(arguments, interrupted, traceback_callers):
    """Yield possible pairs of a signal number and an interrupted frame or one of its callers."""
    # A handler can convert the number to an int subclass, such as signal.Signals. Reading the int value
    # runs none of the subclass's own methods.
    for signum, frame in zip(arguments, arguments[1:]):
        if (
            issubclass(type(signum), int)
            and type(signum) is not bool
            and type(frame) is types.FrameType
            and (frame in traceback_callers or runs_within(interrupted, {frame}))
        ):
            yield int.__index__(signum), frame


def enclosing_handler_frames(frame, reported_caller, forwarding_frame):
    """Yield frames that could have passed the signal arguments to this frame."""
    while frame is not None and frame is not reported_caller and frame is not forwarding_frame:
        yield frame
        frame = frame.f_back


def raised_by_signal_handler(error, earlier, handlers_before, operation):
    """Whether a Python signal handler raised the error, or an exception the error carries."""
    forwarding_frame = BaseException.__traceback__.__get__(error).tb_frame
    handlers_after = None
    handlers = None
    operation_functions = None

    def is_operation_entry(frame, arguments):
        nonlocal operation_functions
        if frame.f_back is not forwarding_frame:
            return False
        if operation_functions is None:
            operation_functions = tuple(callable_functions((operation,)))
        return any(matches_callable_frame(frame, arguments, *callback) for callback in operation_functions)

    for frames in tracebacks_in_call(error, earlier, forwarding_frame):
        traceback_callers = set()
        for interrupted, frame in zip(frames, frames[1:]):
            traceback_callers.add(interrupted)
            if frame.f_back is not interrupted:
                continue
            arguments = positional_arguments(frame)
            reported_signals = tuple(signal_arguments(arguments, interrupted, traceback_callers))
            missing_arguments = any(argument is UNBOUND for argument in arguments)
            if not reported_signals and not missing_arguments:
                continue
            if handlers_after is None:
                handlers_after = installed_signal_handlers()
            for signum, reported_caller in reported_signals:
                # A signal number and a frame can also be ordinary arguments to a logging helper.
                candidates = tuple(callable_functions((handlers_before.get(signum), handlers_after.get(signum))))
                if not candidates:
                    continue
                for candidate in enclosing_handler_frames(frame, reported_caller, forwarding_frame):
                    candidate_arguments = arguments if candidate is frame else positional_arguments(candidate)
                    if any(matches_callable_frame(candidate, candidate_arguments, *callback) for callback in candidates):
                        # A registered wrapper can delegate the arguments, but so can stdout's own entry frame.
                        if candidate is frame or not is_operation_entry(candidate, candidate_arguments):
                            return True
            if not missing_arguments:
                continue
            if handlers is None:
                handlers = list(callable_functions((*handlers_before.values(), *handlers_after.values())))
            # A nested invocation can be a handler even when it runs the same function as stdout.
            if any(matches_callable_frame(frame, arguments, *callback) for callback in handlers):
                if not is_operation_entry(frame, arguments):
                    return True
    return False


def try_forwarding_call(operation, *args, method=None):
    """Return the call's success and result, propagating an exception from a Python signal handler."""
    # Retain the exceptions so their ids stay valid throughout the call.
    earlier = {
        id(exception): (exception, BaseException.__traceback__.__get__(exception))
        for exception in exception_chain(sys.exc_info()[1])
    }
    # A one-shot handler can replace itself before it raises.
    handlers = installed_signal_handlers()
    resolved_operation = None
    try:
        if method is not None:
            operation = getattr(operation, method)
        resolved_operation = operation
        return True, operation(*args)
    except TimeoutError:
        # A host deadline must reach the host even when render cannot trace it to a handler.
        raise
    except (OSError, ValueError) as error:
        if raised_by_signal_handler(error, earlier, handlers, resolved_operation):
            raise
        return False, None


def write_render_stdout(text, *, flush=False):
    stream = sys.stdout
    if stream is None:
        return
    written, _ = try_forwarding_call(stream, text, method="write")
    if written and flush:
        try_forwarding_call(stream, method="flush")


def native_stdout_chunks(descriptor, size):
    offset = 0
    while offset < size:
        # A failed read loses only forwarded output, like a failed stdout write.
        read, chunk = try_forwarding_call(os.pread, descriptor, min(size - offset, NATIVE_STDOUT_CHUNK_SIZE), offset)
        if not read or not chunk:
            return
        yield chunk
        offset += len(chunk)


def write_binary_stdout(buffer, data):
    # TextIOWrapper passes its buffer bytes and ignores what write returns. Render does the same, except
    # that it finishes a write that reports writing only part of the data.
    while data:
        success, written = try_forwarding_call(buffer, data, method="write")
        if not success:
            return False
        if written is None:
            buffer_type = type(buffer)
            if issubclass(buffer_type, io.RawIOBase):
                # A raw stream returns None when a non-blocking write would block.
                return False
            if buffer_type is weakref.ProxyType or buffer_type is weakref.CallableProxyType:
                # Only standard weak reference proxies need a dynamic check of their target.
                classified, raw = try_forwarding_call(isinstance, buffer, io.RawIOBase)
                if not classified or raw:
                    return False
        if not issubclass(type(written), int) or type(written) is bool:
            return True
        written = int.__index__(written)
        if written >= len(data):
            return True
        if written <= 0:
            return False
        data = data[written:]
    return True


def uses_text_wrapper_write(stream):
    """Whether the stream writes through io.TextIOWrapper.write, which encodes text into its buffer."""
    if not isinstance(stream, io.TextIOWrapper):
        return False
    write = stream.write
    return type(write) is types.BuiltinMethodType and write == io.TextIOWrapper.write.__get__(stream)


def text_stream_encoding(stream):
    """Return the encoding a custom stream reports, unless it is UTF-8 or unknown."""
    try:
        encoding = getattr(stream, "encoding", None)
        return None if codecs.lookup(encoding).name == "utf-8" else encoding
    except (LookupError, TypeError):
        return None


def representable_text(text, encoding):
    """Replace characters that the encoding cannot represent with backslash escapes."""
    if encoding is None:
        return text
    pieces = []
    remaining = text
    while remaining:
        try:
            remaining.encode(encoding)
        except UnicodeEncodeError as error:
            escaped, end = codecs.backslashreplace_errors(error)
            pieces.extend((remaining[:error.start], escaped))
            remaining = remaining[end:]
        except (LookupError, UnicodeError):
            return text
        else:
            pieces.append(remaining)
            break
    return "".join(pieces)


def forward_native_stdout(output):
    stream = sys.stdout
    if stream is None:
        return
    descriptor = output.fileno()
    size = os.fstat(descriptor).st_size
    # Writing nothing must not flush a stdout that could block on a full pipe.
    if size == 0:
        return
    chunks = native_stdout_chunks(descriptor, size)
    classified, use_buffer = try_forwarding_call(uses_text_wrapper_write, stream)
    if not classified:
        return
    if use_buffer:
        # Flush earlier text before forwarding native bytes, which can use a different encoding.
        flushed, _ = try_forwarding_call(stream, method="flush")
        if not flushed:
            return
        # The stream's own write uses this buffer, even if a subclass overrides the attribute.
        available, buffer = try_forwarding_call(io.TextIOWrapper.buffer.__get__, stream)
        if not available:
            return
        for chunk in chunks:
            if not write_binary_stdout(buffer, chunk):
                return
    else:
        # A wrapper can expose its underlying buffer without using it for the wrapper's writes.
        _, encoding = try_forwarding_call(text_stream_encoding, stream)
        for text in codecs.iterdecode(chunks, "utf-8", errors="replace"):
            written, _ = try_forwarding_call(stream, representable_text(text, encoding), method="write")
            if not written:
                return
    try_forwarding_call(stream, method="flush")


def print_status(message, *, flush=False):
    write_render_stdout(f"{message}\n", flush=flush)


def read_json(root, path, *, object_pairs_hook=None, parse_int=int, parent_fd=None):
    parent = open_input_directory(root, path.parent) if parent_fd is None else nullcontext(parent_fd)
    with parent as directory:
        with open_regular_input(directory, path.name) as source:
            contents = source.read().decode("utf-8")
    try:
        return json.loads(contents, object_pairs_hook=object_pairs_hook, parse_int=parse_int)
    except RecursionError as error:
        raise ValueError("JSON nesting is too deep") from error


def unique_object(pairs):
    values = {}
    for key, value in pairs:
        if key in values:
            raise ValueError(f"duplicate key {KEY_REPR.repr(key)}")
        values[key] = value
    return values


def timestamp_object(pairs):
    values = {}
    for key, value in pairs:
        values[key] = DUPLICATE_TIMESTAMP if key in values else value
    return values


def read_preview_config(root, path, *, object_pairs_hook=unique_object, parse_int=int, parent_fd=None):
    try:
        config = read_json(root, path, object_pairs_hook=object_pairs_hook, parse_int=parse_int, parent_fd=parent_fd)
        if not isinstance(config, dict):
            raise ValueError("expected a JSON object")
    except FileNotFoundError as error:
        raise FileNotFoundError(error.errno, error.strerror, str(path)) from error
    except OSError as error:
        raise OSError(f"{path}: {error}") from error
    except ValueError as error:
        raise ValueError(f"{path.name}: {error}") from error
    return config


def valid_timestamp(value):
    return type(value) in (int, float) and 0 <= value <= MAX_METAL_TIME


def read_preview_times(root, indexed, *, warn=None):
    path = Path("gallery/preview-times.json")
    # The native renderer consumes floating-point seconds. Parsing numbers this way
    # also lets the build diagnose arbitrarily large integers one entry at a time.
    times = read_preview_config(root, path, object_pairs_hook=timestamp_object, parse_int=float)
    unknown = set(times) - set(indexed)
    if unknown:
        message = f"{path.name}: unknown indexed shaders: {format_keys(unknown)}"
        if warn is None:
            raise ValueError(message)
        warn(message)
        for shader_id in unknown:
            del times[shader_id]

    for shader_id, time in times.items():
        if valid_timestamp(time):
            continue
        if time is DUPLICATE_TIMESTAMP:
            reason = f"duplicate key {shader_id!r}"
        else:
            reason = f"timestamp for {shader_id!r} must be a nonnegative number within the finite Metal float range"
        message = f"{path.name}: {reason}"
        if warn is None:
            raise ValueError(message)
        warn(f"{message}. Skipping the frame time check for {shader_id}.")
        times[shader_id] = None
    return times


def read_provenance(root, *, parent_fd=None):
    try:
        return read_preview_config(root, PROVENANCE_PATH, parent_fd=parent_fd)
    except FileNotFoundError:
        return {}


def file_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def output_is_link(directory, path):
    try:
        mode = os.stat(path.name, dir_fd=directory, follow_symlinks=False).st_mode
    except FileNotFoundError:
        return False
    except OSError as error:
        raise OSError(f"{path}: {error}") from error
    if stat.S_ISLNK(mode):
        return True
    if not stat.S_ISREG(mode):
        raise OSError(f"{path}: expected a regular file or symlink")
    return False


@contextmanager
def open_render_previews(gallery, *, missing_ok=False):
    try:
        descriptor = os.open(PREVIEW_DIRECTORY.name, DIRECTORY_FLAGS, dir_fd=gallery)
    except OSError as error:
        if not (missing_ok and isinstance(error, FileNotFoundError)):
            raise OSError(error.errno, error.strerror, str(PREVIEW_DIRECTORY)) from error
        descriptor = None
    try:
        yield descriptor
    finally:
        if descriptor is not None:
            os.close(descriptor)


@contextmanager
def open_render_lock(gallery):
    flags = os.O_NOFOLLOW | os.O_NONBLOCK
    try:
        with file_io(RENDER_LOCK_PATH):
            try:
                descriptor = os.open(RENDER_LOCK_PATH.name, flags | os.O_RDWR, dir_fd=gallery)
            except PermissionError:
                descriptor = os.open(RENDER_LOCK_PATH.name, flags | os.O_RDONLY, dir_fd=gallery)
    except FileNotFoundError as error:
        raise FileNotFoundError(
            error.errno, f"missing lock file. {RENDER_LOCK_RESTORE_INSTRUCTIONS}",
            str(RENDER_LOCK_PATH),
        ) from error
    try:
        with file_io(RENDER_LOCK_PATH):
            if not stat.S_ISREG(os.fstat(descriptor).st_mode):
                raise OSError("expected a regular file")
        yield descriptor
    finally:
        os.close(descriptor)


def try_render_lock(descriptor):
    """Take the exclusive lock without waiting, and return False when it may be held elsewhere."""
    with file_io(RENDER_LOCK_PATH):
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as error:
            # Some filesystems report a held lock as EACCES, which can also mean locking was refused.
            # Callers wait with a blocking lock, which raises the error again if locking cannot work.
            if error.errno not in (errno.EWOULDBLOCK, errno.EAGAIN, errno.EACCES):
                raise
            return False
    return True


def wait_for_render_lock(descriptor):
    print_status(f"Waiting for another gallery render to finish publishing ({RENDER_LOCK_PATH})", flush=True)
    with file_io(RENDER_LOCK_PATH):
        fcntl.flock(descriptor, fcntl.LOCK_EX)


def require_current_render_lock(gallery, descriptor):
    # Another render that opens a replacement file would lock a different file and publish alongside this one.
    # A check cannot close the window before the next rename, so the lock file must stay in place during renders.
    with file_io(RENDER_LOCK_PATH):
        try:
            current = os.stat(RENDER_LOCK_PATH.name, dir_fd=gallery, follow_symlinks=False)
        except FileNotFoundError:
            raise OSError(f"lock file was removed. {RENDER_LOCK_RESTORE_INSTRUCTIONS}") from None
        if not os.path.samestat(current, os.fstat(descriptor)):
            raise OSError(
                "lock file was replaced while this render was running. Render again after all gallery renders exit"
            )


def acquire_render_lock(gallery, descriptor):
    require_current_render_lock(gallery, descriptor)
    if not try_render_lock(descriptor):
        wait_for_render_lock(descriptor)
    require_current_render_lock(gallery, descriptor)


def check_render_lock(gallery, descriptor):
    # Confirm the current lock file can be locked, then release it before native work.
    acquire_render_lock(gallery, descriptor)
    with file_io(RENDER_LOCK_PATH):
        fcntl.flock(descriptor, fcntl.LOCK_UN)


def read_render_provenance(root, gallery, *, full_render, report_warning, reported=None):
    """Return the provenance records and, for a full render, why they must be rebuilt.

    Warn about that reason unless it matches the reason already reported.
    """
    try:
        if output_is_link(gallery, PROVENANCE_PATH):
            raise ValueError(f"{PROVENANCE_PATH}: provenance is a symlink")
        return read_provenance(root, parent_fd=gallery), None
    except ValueError as error:
        if not full_render:
            raise ValueError(
                f"{error}. Rebuild preview provenance with a full render. "
                "Omit --shader or list every indexed ID with repeated --shader flags."
            ) from error
        issue = str(error)
        if issue != reported:
            report_warning(f"{issue}. Rebuilding preview provenance with a full render.")
        return {}, issue


def remove_staged_provenance(gallery, name, report_warning=None):
    try:
        os.unlink(name, dir_fd=gallery)
    except FileNotFoundError:
        pass
    except OSError as error:
        if report_warning is not None:
            report_warning(f"Could not remove temporary provenance file {PROVENANCE_PATH.with_name(name)}: {error}")


def reserve_render_provenance(gallery, cleanup, report_warning):
    name = f".{PROVENANCE_PATH.name}.{token_hex(8)}.tmp"

    def open_relative(path, flags):
        descriptor = os.open(path, flags | os.O_NOFOLLOW, 0o666, dir_fd=gallery)
        cleanup.callback(remove_staged_provenance, gallery, name, report_warning)
        return descriptor

    with file_io(PROVENANCE_PATH.with_name(name)):
        target = open(name, "x", encoding="utf-8", opener=open_relative)
    return name, target


def stage_render_provenance(gallery, cleanup, provenance, report_warning):
    name, target = reserve_render_provenance(gallery, cleanup, report_warning)
    path = PROVENANCE_PATH.with_name(name)
    with close_output(target, path):
        with file_io(path):
            target.write(json.dumps(provenance, indent=2, sort_keys=True) + "\n")
            target.flush()
            sync_descriptor(target.fileno())
    return name


def install_render_provenance(gallery, staged, lock_descriptor, report_warning):
    require_current_render_lock(gallery, lock_descriptor)
    replace_render_output(
        staged, gallery, PROVENANCE_PATH, source_directory=gallery, report_warning=report_warning,
    )
    try:
        sync_descriptor(gallery)
    except OSError as error:
        report_warning(f"Could not flush {PREVIEW_DIRECTORY.parent}/ to disk after installing {PROVENANCE_PATH}: {error}")


def warn_unrecorded_stills(installed, error, report_warning):
    if not installed:
        return
    names = ", ".join(str(path) for _, path in installed)
    # Repeating the render also refreshes byte-identical records and keeps a provenance rebuild a full render.
    if isinstance(error, Exception):
        report_warning(
            f"Installed {names} but could not record them in {PROVENANCE_PATH}: {error}. "
            "Run the same render again after resolving the error."
        )
    else:
        # A synchronous interruption can also occur after a successful provenance rename.
        report_warning(
            f"Installed {names}, then render was interrupted. "
            f"{PROVENANCE_PATH} may not record them. Run the same render again."
        )


def record_installed_stills(
    gallery, lock_descriptor, cleanup, previous, staged_records, installed, pending, report_warning,
):
    # Keep the refreshed records for installed and byte-identical stills.
    completed = dict(staged_records)
    for shader_id, _ in pending:
        del completed[shader_id]
    recorded = {**previous, **completed}
    _, failed_path = pending[0]
    try:
        manifest = stage_render_provenance(gallery, cleanup, recorded, report_warning)
        install_render_provenance(gallery, manifest, lock_descriptor, report_warning)
    except OSError as error:
        warn_unrecorded_stills(installed, error, report_warning)
        return

    invalid = [str(path) for shader_id, path in pending if not valid_provenance_record(previous.get(shader_id))]
    if not invalid:
        outcome = f"Previous records for {failed_path} and later pending new or changed stills were preserved."
    else:
        outcome = f"Missing or invalid provenance for {', '.join(invalid)}. "
        outcome += "Render it again." if len(invalid) == 1 else "Render them again."
        if len(invalid) < len(pending):
            outcome += " Previous records for the other pending new or changed stills were preserved."
    names = ", ".join(str(path) for _, path in installed)
    report_warning(f"Recorded installed stills in {PROVENANCE_PATH}: {names}. {outcome}")


def check_output_writable(directory, path):
    name = f".shader-gallery.{token_hex(8)}.tmp"
    try:
        descriptor = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=directory)
    except OSError as error:
        raise OSError(error.errno, f"cannot create files in {path}/: {error.strerror or error}") from error
    os.close(descriptor)
    try:
        os.unlink(name, dir_fd=directory)
    except OSError as error:
        raise OSError(error.errno, f"cannot remove {path / name}: {error.strerror or error}") from error


def sync_descriptor(descriptor):
    # On macOS, fsync leaves data in the drive cache, so it can still be lost on power failure.
    full_sync = getattr(fcntl, "F_FULLFSYNC", None)
    while full_sync is not None:
        try:
            fcntl.fcntl(descriptor, full_sync)
            return
        except InterruptedError:
            # Older Python versions can return EINTR after a signal handler that returns.
            continue
        except OSError as error:
            # Filesystems without F_FULLFSYNC report different unsupported-operation errors.
            # Other errors mean the flush failed, and a later fsync could hide that.
            if error.errno not in (errno.ENOTSUP, errno.EOPNOTSUPP, errno.EINVAL, errno.ENOTTY, errno.ENOSYS):
                raise
            break
    os.fsync(descriptor)


def replace_render_output(staged, directory, path, *, report_warning, source_directory=None):
    try:
        staged_info = os.stat(staged, dir_fd=source_directory, follow_symlinks=False)
        try:
            os.replace(staged, path.name, src_dir_fd=source_directory, dst_dir_fd=directory)
        except OSError as error:
            # A network filesystem can retry a rename that already took effect and report the retry's error.
            if not holds_staged_output(directory, path, staged_info):
                raise
            report_warning(f"{path}: rename reported an error after it took effect: {error}")
    except OSError as error:
        raise OSError(f"{path}: {error}") from error


def holds_staged_output(directory, path, staged_info):
    try:
        current = os.stat(path.name, dir_fd=directory, follow_symlinks=False)
    except OSError:
        return False
    return os.path.samestat(current, staged_info)


def preview_needs_update(previews, path, staged):
    try:
        contents = staged.read_bytes()
    except OSError as error:
        raise OSError(f"Could not read staged preview {staged}: {error}") from error
    if output_is_link(previews, path):
        return True
    try:
        with ExitStack() as existing:
            try:
                source = existing.enter_context(open_regular_input(previews, path.name))
            except FileNotFoundError:
                return True
            return source.read() != contents
    except OSError as error:
        raise OSError(f"{path}: {error}") from error


def check_render_device(scratch_device, gallery, previews):
    if previews is None:
        directory, path = gallery, PREVIEW_DIRECTORY.parent
    else:
        directory, path = previews, PREVIEW_DIRECTORY
    if os.fstat(directory).st_dev != scratch_device:
        raise OSError(
            f".cache/gallery is on a different filesystem from {path}/. "
            "Render moves stills from .cache/gallery into gallery/previews/ and creates that "
            "directory in gallery/ when it is missing. Keep them on the same filesystem."
        )


def render(root, index, args, *, cli=False):
    indexed = index["shaders"]
    requested = set(args.shader or indexed)
    preview_times = read_preview_times(root, indexed)
    unknown = requested - set(indexed)
    if unknown:
        raise ValueError(f"Unknown indexed shader: {', '.join(sorted(unknown))}")
    shader_ids = [shader_id for shader_id in indexed if shader_id in requested]
    preview_paths = {shader_id: PREVIEW_DIRECTORY / f"{shader_id}.webp" for shader_id in shader_ids}
    full_render = len(shader_ids) == len(indexed)

    require_render_signal_context()
    warnings = []
    pending_stops = {}
    # Close the publication lock and scratch before reporting warnings or delivering signals.
    with ExitStack() as stops, ExitStack() as outputs:
        gallery = outputs.enter_context(open_input_directory(root, PREVIEW_DIRECTORY.parent))
        with open_render_previews(gallery, missing_ok=True) as previews:
            if previews is not None:
                for path in preview_paths.values():
                    output_is_link(previews, path)
            _, provenance_issue = read_render_provenance(
                root, gallery, full_render=full_render, report_warning=warn_quietly,
            )
            cache = root / ".cache/gallery"
            cache.mkdir(parents=True, exist_ok=True)
            scratch = Path(outputs.enter_context(tempfile.TemporaryDirectory(dir=cache)))
            check_render_device(scratch.stat().st_dev, gallery, previews)
            check_output_writable(gallery, PREVIEW_DIRECTORY.parent)
            lock_descriptor = outputs.enter_context(open_render_lock(gallery))
            check_render_lock(gallery, lock_descriptor)
            # Identical stills need only read access.
            if previews is not None and not os.access(PREVIEW_DIRECTORY.name, os.W_OK, dir_fd=gallery):
                warn_quietly(
                    f"{PREVIEW_DIRECTORY}/ is not writable. Render will fail after native work "
                    "if a selected still is new or changed."
                )
        staged_records = {}
        stage_render(root, shader_ids, preview_times, staged_records, scratch)
        defer_stops = stops.enter_context(
            defer_render_signals(pending_stops, warnings, prepare_publication_stderr(), cli=cli)
        )
        publish_render(
            root, gallery, scratch, preview_paths, staged_records,
            lock_descriptor=lock_descriptor, full_render=full_render, provenance_issue=provenance_issue,
            defer_stops=defer_stops, report_warning=warnings.append,
        )

    if not pending_stops:
        print_status(f"Rendered {len(shader_ids)} gallery stills in {root / PREVIEW_DIRECTORY}")


def publish_render(
    root, gallery, scratch, preview_paths, staged_records, *,
    lock_descriptor, full_render, defer_stops, report_warning, provenance_issue=None,
):
    # Render owns the descriptor until publication and cleanup have finished.
    acquire_render_lock(gallery, lock_descriptor)
    with ExitStack() as outputs:
        # Another render may have published while this one was staging.
        previous, _ = read_render_provenance(
            root, gallery, full_render=full_render, report_warning=report_warning, reported=provenance_issue,
        )
        previews = outputs.enter_context(open_render_previews(gallery, missing_ok=True))
        scratch_device = scratch.stat().st_dev
        check_render_device(scratch_device, gallery, previews)
        staged_manifest = stage_render_provenance(gallery, outputs, {**previous, **staged_records}, report_warning)

        if previews is None:
            try:
                os.mkdir(PREVIEW_DIRECTORY.name, dir_fd=gallery)
            except FileExistsError:
                pass
            except OSError as error:
                raise OSError(f"{PREVIEW_DIRECTORY}: {error}") from error
            previews = outputs.enter_context(open_render_previews(gallery))
            check_render_device(scratch_device, gallery, previews)

        changed = [
            (shader_id, path) for shader_id, path in preview_paths.items()
            if preview_needs_update(previews, path, scratch / path.name)
        ]
        # Stills installed since provenance last matched them.
        unrecorded = []
        defer_stops()
        try:
            for entry in changed:
                _, path = entry
                # Another render may have published on a replacement lock. Our snapshot is no longer safe to write.
                require_current_render_lock(gallery, lock_descriptor)
                try:
                    replace_render_output(scratch / path.name, previews, path, report_warning=report_warning)
                except OSError:
                    if unrecorded:
                        # Free the obsolete manifest's space. The cleanup callback reports a file left behind.
                        remove_staged_provenance(gallery, staged_manifest)
                        record_installed_stills(
                            gallery, lock_descriptor, outputs, previous, staged_records,
                            unrecorded, changed[len(unrecorded):], report_warning,
                        )
                        # record_installed_stills reports its own outcome, including failure.
                        unrecorded = []
                    raise
                unrecorded.append(entry)
            install_render_provenance(gallery, staged_manifest, lock_descriptor, report_warning)
        except BaseException as error:
            warn_unrecorded_stills(unrecorded, error, report_warning)
            raise


def run_render_command(command, scratch):
    # A file gives the child a stdout that stays writable even if the gallery's own reader goes away.
    # Render waits for the child to exit, not for a background process that inherited the file to close it.
    with tempfile.TemporaryFile(dir=scratch) as output:
        descriptor = output.fileno()
        flags = fcntl.fcntl(descriptor, fcntl.F_GETFL)
        fcntl.fcntl(descriptor, fcntl.F_SETFL, flags | os.O_APPEND)
        result = subprocess.run(command, stdout=output)
        forward_native_stdout(output)
    result.check_returncode()


def stage_render(root, shader_ids, preview_times, provenance, scratch):
    installed_tool = shutil.which("holodeck-shader-tool")
    if installed_tool is None:
        raise ValueError("Install holodeck-shader-tool and its matching resource bundle on PATH")
    encoder = shutil.which("cwebp")
    if encoder is None:
        raise ValueError("Install cwebp (brew install webp) to render gallery stills")

    python = str(Path(sys.executable).absolute())
    tool = str(Path(installed_tool).absolute())
    print_status(f"Using Holodeck shader tool: {tool}", flush=True)
    run_render_command(
        [python, "-I", str(root / "tools/checker_bootstrap.py"),
         "verify-native", "--tool", tool, "--python", python],
        scratch,
    )
    run_render_command(
        [tool, "library", "validate", str(root), "--compile", "--python", python],
        scratch,
    )

    for shader_id in shader_ids:
        time = preview_times.get(shader_id, DEFAULT_TIME)
        rendered = scratch / shader_id
        run_render_command(
            [tool, "library", "render", str(root), "shader", shader_id,
             "--times", str(time), "--width", str(WIDTH), "--height", str(HEIGHT),
             "--output-dir", str(rendered), "--python", python],
            scratch,
        )
        assembled = rendered / "source.metal"
        if not assembled.is_file():
            raise ValueError(f"{shader_id}: native renderer did not produce source.metal")
        # A fresh output directory and a single requested time yield one PNG.
        images = list(rendered.glob("*.png"))
        if len(images) != 1:
            raise ValueError(f"{shader_id}: native renderer did not produce exactly one PNG")
        preview = scratch / f"{shader_id}.webp"
        run_render_command(
            [encoder, "-quiet", "-q", "85", "-sharp_yuv", str(images[0]), "-o", str(preview)],
            scratch,
        )
        provenance[shader_id] = {
            "sourceSha256": file_hash(assembled),
            "timeSeconds": time,
            "previewSha256": file_hash(preview),
        }


def require_utf8(value, field):
    try:
        value.encode("utf-8")
    except UnicodeEncodeError as error:
        raise ValueError(f"{field} must be valid UTF-8 text") from error


def read_gallery_metadata(root, path):
    try:
        metadata = read_json(root, path, object_pairs_hook=unique_object)
    except (OSError, ValueError) as error:
        raise ValueError(f"{path}: {error}") from error

    if not isinstance(metadata, dict):
        raise ValueError(f"{path}: expected a JSON object")
    for field in ("name", "shared", "colors"):
        if field not in metadata:
            raise ValueError(f"{path}: missing field {field!r}")
    for field in ("name", "description"):
        value = metadata.get(field, "")
        if not isinstance(value, str):
            raise ValueError(f"{path}: {field} must be a string")
        require_utf8(value, f"{path}: {field}")
    shared = metadata["shared"]
    if not isinstance(shared, list) or not all(isinstance(part, str) for part in shared):
        raise ValueError(f"{path}: shared must be a list of strings")
    colors = metadata["colors"]
    if not isinstance(colors, list) or len(colors) != 2 or any(
        not isinstance(rgb, list) or len(rgb) != 3 or any(
            type(channel) not in (int, float) or not 0 <= channel <= 1 for channel in rgb
        ) for rgb in colors
    ):
        raise ValueError(f"{path}: colors must contain two RGB triplets with channels from 0 to 1")
    return metadata


def card(metadata, shader_id, has_preview, revision):
    name = html.escape(metadata["name"])
    description = html.escape(metadata.get("description", ""))
    id_attr = html.escape(shader_id, quote=True)
    source_url = html.escape(f"{REPOSITORY}/blob/{revision}/shaders/{shader_id}/body.metal", quote=True)
    download_url = html.escape(f"sources/{shader_id}.metal", quote=True)
    if has_preview:
        preview_url = html.escape(f"previews/{shader_id}.webp", quote=True)
        preview = (
            f'<img src="{preview_url}" alt="" width="{WIDTH}" height="{HEIGHT}" '
            'loading="lazy" decoding="async">'
        )
    else:
        colors = [" ".join(str(round(channel * 255)) for channel in rgb)
                  for rgb in metadata["colors"]]
        first, second = colors
        preview = (
            f'<div class="pending" style="--first:rgb({first});--second:rgb({second})">'
            '<span>Preview pending</span></div>'
        )

    return f"""      <article class="shader" id="{id_attr}">
        <div class="preview">{preview}</div>
        <div class="details">
          <h2>{name}</h2>
          <p>{description}</p>
          <div class="links">
            <a class="download" href="{download_url}" download
               aria-label="Download {name} Metal source"><span aria-hidden="true">↓</span> .metal</a>
            <a href="{source_url}" aria-label="View {name} shader body on GitHub">View shader body</a>
          </div>
        </div>
      </article>"""


def page(index, cards):
    collections = [("All", index["shaders"])]
    collections.extend((collection["name"], collection["shaderIDs"])
                       for collection in index.get("collections", []))
    filters = "\n".join(
        f'        <button type="button" aria-pressed="{str(position == 0).lower()}" '
        f'data-shaders="{html.escape(" ".join(shader_ids), quote=True)}">{html.escape(name)}</button>'
        for position, (name, shader_ids) in enumerate(collections)
    )
    card_markup = "\n".join(cards)
    total = len(cards)
    count = f"{total} shader{'s' if total != 1 else ''}"
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="description" content="Browse the Holodeck shader catalog and download the assembled Metal source.">
  <meta name="color-scheme" content="dark">
  <title>Holodeck Shader Gallery</title>
  <link rel="stylesheet" href="style.css">
  <script src="gallery.js" defer></script>
</head>
<body>
  <header class="masthead">
    <div class="container masthead-inner">
      <a href="./" class="brand"><span class="mark" aria-hidden="true"></span>Holodeck</a>
      <a class="repository" href="{REPOSITORY}">GitHub <span aria-hidden="true">↗</span></a>
    </div>
  </header>
  <main class="container">
    <div class="intro">
      <h1>Shader Gallery</h1>
      <p>Explore Holodeck’s scenes and download the Metal source.</p>
    </div>
    <div class="toolbar">
      <nav class="filters" aria-label="Shader collections" hidden>
{filters}
      </nav>
      <p class="count" role="status">{count}</p>
    </div>
    <div class="grid">
{card_markup}
    </div>
  </main>
</body>
</html>
"""


def warn(message):
    print(f"{WARNING_PREFIX}{message}", file=sys.stderr)


def valid_provenance_record(record):
    return (
        isinstance(record, dict)
        and valid_timestamp(record.get("timeSeconds"))
        and all(
            isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest)
            for digest in (record.get("sourceSha256"), record.get("previewSha256"))
        )
    )


def preview_issue(assembled, preview, record, expected_time):
    if not valid_provenance_record(record):
        return "preview provenance is missing or invalid"
    if record["sourceSha256"] != file_hash(assembled):
        return "preview source differs from the download"
    if record["previewSha256"] != file_hash(preview):
        return "preview image differs from its recorded hash"
    if expected_time is not None and record["timeSeconds"] != expected_time:
        return "preview timestamp changed"
    return None


def uncommitted_inputs(root, metadata_by_id):
    paths = ["index.json", "shader_checker.lock.json"]
    shared = set()
    for shader_id, metadata in metadata_by_id.items():
        paths.extend((f"shaders/{shader_id}/body.metal", f"shaders/{shader_id}/metadata.json"))
        shared.update(metadata["shared"])
    paths.extend(f"shared/{part}.metal" for part in sorted(shared))
    return subprocess.check_output(
        ["git", "-C", str(root), "--literal-pathspecs", "status", "--porcelain=v1",
         "--untracked-files=all", "--", *paths],
    )


def write_warning_summary(warnings, *, failed=False, failure_detail=None):
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if not summary_path:
        return
    failure_sections = []
    if failed:
        failure_sections.append("Gallery build failed. The preview check was incomplete. See the step log for details.")
        if failure_detail:
            failure_sections.append("<pre>" + html.escape(failure_detail) + "</pre>")
    sections = list(failure_sections)
    if warnings:
        sections.append("<pre>" + html.escape("\n".join(warnings)) + "</pre>")
    elif not failed:
        sections.append("No gallery warnings.")

    def formatted_summary(parts):
        return ("### Shader gallery preview check\n\n" + "\n\n".join(parts) + "\n\n").encode("utf-8")

    try:
        with Path(summary_path).open("ab") as summary:
            remaining = STEP_SUMMARY_LIMIT - os.fstat(summary.fileno()).st_size
            content = formatted_summary(sections)
            if len(content) > remaining:
                notice = "The full gallery report exceeds the GitHub Actions summary size limit. See the step log."
                content = formatted_summary([*failure_sections, notice])
                if len(content) > remaining:
                    content = formatted_summary([*failure_sections[:1], notice])
            if len(content) <= remaining:
                summary.write(content)
            else:
                warn("Could not fit the gallery report notice in the GitHub Actions summary. See the step log.")
    except (OSError, UnicodeError) as error:
        warn(f"Could not write the GitHub Actions summary: {error}")


def valid_id(value):
    return isinstance(value, str) and len(value) <= 100 and SHADER_ID_PATTERN.fullmatch(value) is not None


def format_keys(keys):
    return ", ".join(key if valid_id(key) else KEY_REPR.repr(key) for key in sorted(keys))


def unique_shader_ids(shader_ids, field, report_warning):
    unique = []
    seen = set()
    for position, shader_id in enumerate(shader_ids):
        if shader_id in seen:
            message = f"{field}[{position}]: duplicate shader ID {shader_id!r}"
            if report_warning is None:
                raise ValueError(message)
            report_warning(f"{message}. Keeping the first occurrence.")
            continue
        seen.add(shader_id)
        unique.append(shader_id)
    return unique


def read_gallery_index(root, *, report_warning=None):
    path = Path("index.json")
    try:
        index = read_json(root, path, object_pairs_hook=unique_object)
    except (OSError, ValueError) as error:
        raise ValueError(f"{path.name}: {error}") from error
    if not isinstance(index, dict):
        raise ValueError(f"{path.name}: expected a JSON object")

    shader_ids = index.get("shaders")
    if not isinstance(shader_ids, list) or not shader_ids:
        raise ValueError(f"{path.name}: shaders must be a nonempty list of shader IDs")
    for position, shader_id in enumerate(shader_ids):
        if not valid_id(shader_id):
            raise ValueError(
                f"{path.name}: shaders[{position}] must be a lowercase hyphen-separated shader ID"
                f" of at most 100 characters, got {reprlib.repr(shader_id)}"
            )
    index["shaders"] = unique_shader_ids(shader_ids, f"{path.name}: shaders", report_warning)
    indexed = set(index["shaders"])

    default = index.get("defaultShaderID")
    if not isinstance(default, str) or default not in indexed:
        raise ValueError(f"{path.name}: defaultShaderID must identify an indexed shader")

    collections = index.get("collections", [])
    if not isinstance(collections, list):
        raise ValueError(f"{path.name}: collections must be a list")
    collection_ids = set()
    for position, collection in enumerate(collections):
        entry = f"{path.name}: collections[{position}]"
        if not isinstance(collection, dict):
            raise ValueError(f"{entry} must be an object")
        collection_id = collection.get("id")
        if not valid_id(collection_id):
            raise ValueError(
                f"{entry}.id must be a lowercase hyphen-separated ID of at most 100 characters,"
                f" got {reprlib.repr(collection_id)}"
            )
        if collection_id == "all":
            raise ValueError(f"{entry}.id: 'all' is reserved")
        if collection_id in collection_ids:
            raise ValueError(f"{entry}.id: duplicate collection ID {collection_id!r}")
        collection_ids.add(collection_id)
        name = collection.get("name")
        if not isinstance(name, str) or not name.strip():
            raise ValueError(f"{entry}.name must be a nonempty string")
        require_utf8(name, f"{entry}.name")
        members = collection.get("shaderIDs")
        if not isinstance(members, list) or not members or any(
            not isinstance(shader_id, str) or shader_id not in indexed for shader_id in members
        ):
            raise ValueError(f"{entry}.shaderIDs must be a nonempty list of indexed shader IDs")
        collection["shaderIDs"] = unique_shader_ids(members, f"{entry}.shaderIDs", report_warning)

    return index


def build(root, *, checker_artifact=None):
    warnings = []

    def build_warning(message):
        warn(message)
        warnings.append(message)

    failed = True
    failure_detail = None
    try:
        index = read_gallery_index(root, report_warning=build_warning)
        build_site(root, index, build_warning, checker_artifact)
        failed = False
    except AssemblyError as error:
        failure_detail = error.summary
        raise
    finally:
        write_warning_summary(warnings, failed=failed, failure_detail=failure_detail)


def replace_site(site, destination, report_warning):
    if not destination.exists():
        site.replace(destination)
        return

    backup = Path(tempfile.mkdtemp(prefix=".gallery-backup-", dir=destination.parent))
    try:
        destination.replace(backup)
    except OSError:
        backup.rmdir()
        raise

    try:
        site.replace(destination)
    except OSError as install_error:
        try:
            backup.replace(destination)
        except OSError as restore_error:
            raise OSError(
                f"Could not install gallery: {install_error}. "
                f"Could not restore the previous site from {backup}: {restore_error}"
            ) from restore_error
        raise

    try:
        shutil.rmtree(backup)
    except OSError as error:
        report_warning(f"Could not remove previous gallery backup at {backup}: {error}")


def process_status(returncode):
    if returncode >= 0:
        return f"exit status {returncode}"
    try:
        return f"terminated by {signal.Signals(-returncode).name}"
    except ValueError:
        return f"terminated by signal {-returncode}"


class AssemblyError(ValueError):
    def __init__(self, shader_id, reason, excerpt):
        message = f"Could not assemble shader {shader_id!r} ({reason})"
        super().__init__(message)
        self.summary = f"{message}\n{excerpt}" if excerpt else message


def run_assembly(command, shader_id):
    head = bytearray()
    tail = bytearray()
    tail_limit = CHECKER_SUMMARY_LIMIT - CHECKER_SUMMARY_HEAD
    truncated = False
    decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")

    def forward(chunk, *, final=False):
        nonlocal truncated
        text = decoder.decode(chunk, final=final)
        sys.stderr.write(text)
        sys.stderr.flush()
        encoded = text.encode("utf-8")
        head_remaining = CHECKER_SUMMARY_HEAD - len(head)
        head.extend(encoded[:head_remaining])
        tail.extend(encoded[head_remaining:])
        if len(tail) > tail_limit:
            del tail[:-tail_limit]
            truncated = True

    deadline = monotonic() + CHECKER_TIMEOUT
    with subprocess.Popen(command, stdin=subprocess.DEVNULL, stderr=subprocess.PIPE) as checker:
        try:
            descriptor = checker.stderr.fileno()
            os.set_blocking(descriptor, False)
            with selectors.DefaultSelector() as selector:
                selector.register(descriptor, selectors.EVENT_READ)
                while checker.poll() is None:
                    remaining_time = deadline - monotonic()
                    if remaining_time <= 0:
                        break
                    if not selector.select(timeout=min(0.1, remaining_time)):
                        continue
                    try:
                        chunk = os.read(descriptor, 8192)
                    except BlockingIOError:
                        continue
                    if not chunk:
                        break
                    forward(chunk)

            try:
                status = checker.wait(timeout=max(0, deadline - monotonic()))
            except subprocess.TimeoutExpired:
                checker.kill()
                checker.wait()
                failure = f"timed out after {CHECKER_TIMEOUT} seconds"
            else:
                failure = process_status(status) if status else None

            # An inherited writer can outlive the checker. Drain only the bytes already queued.
            queued = array("i", [0])
            fcntl.ioctl(descriptor, termios.FIONREAD, queued, True)
            remaining = queued[0]
            while remaining:
                chunk = os.read(descriptor, min(remaining, 8192))
                if not chunk:
                    break
                forward(chunk)
                remaining -= len(chunk)
        except BaseException:
            checker.kill()
            checker.wait()
            raise

    forward(b"", final=True)
    if failure is not None:
        if truncated:
            excerpt = "\n".join((
                head.decode("utf-8", errors="ignore").rstrip(),
                "[Middle of checker output omitted. See the step log.]",
                tail.decode("utf-8", errors="ignore").rstrip(),
            ))
        else:
            excerpt = (head + tail).decode("utf-8").rstrip()
        raise AssemblyError(shader_id, failure, excerpt)


def copy_previews(root, indexed, destination, report_warning):
    path = PREVIEW_DIRECTORY
    copied = set()
    orphans = set()
    with ExitStack() as directory_context:
        try:
            directory = directory_context.enter_context(open_input_directory(root, path))
            filenames = sorted(name for name in os.listdir(directory) if name.endswith(".webp"))
        except FileNotFoundError:
            return copied, orphans
        except OSError as error:
            report_warning(f"Skipping previews in {path}: {error}")
            return copied, orphans

        for name in filenames:
            shader_id = Path(name).stem
            with ExitStack() as file_context:
                try:
                    source = file_context.enter_context(open_regular_input(directory, name))
                except OSError as error:
                    report_warning(f"Skipping preview {str(path / name)!r}: {error}")
                    continue

                if shader_id in indexed:
                    with (destination / name).open("wb") as target:
                        shutil.copyfileobj(source, target)
                    copied.add(shader_id)
                else:
                    orphans.add(shader_id)
    return copied, orphans


def copy_gallery_assets(root, destination):
    gallery = Path("gallery")
    with open_input_directory(root, gallery) as directory:
        for name in ("style.css", "gallery.js"):
            source_path = gallery / name
            target_path = destination / name
            with ExitStack() as files:
                with file_io(source_path):
                    source = files.enter_context(open_regular_input(directory, name))
                with file_io(target_path):
                    target = target_path.open("wb")
                with close_output(target, target_path):
                    while True:
                        with file_io(source_path):
                            chunk = source.read(64 * 1024)
                        if not chunk:
                            break
                        with file_io(target_path):
                            target.write(chunk)


def build_site(root, index, build_warning, checker_artifact):
    revision = subprocess.check_output(
        ["git", "-C", str(root), "rev-parse", "HEAD"], text=True,
    ).strip()
    indexed = index["shaders"]
    try:
        preview_times = read_preview_times(root, indexed, warn=build_warning)
    except (OSError, ValueError) as error:
        build_warning(f"{error}. Skipping preview timestamp comparisons.")
        preview_times = None
    try:
        provenance = read_provenance(root)
    except (OSError, ValueError) as error:
        build_warning(f"Cannot read preview provenance: {error}")
        provenance = {}

    destination = root / "dist/HolodeckShaders"
    destination.parent.mkdir(exist_ok=True)

    with tempfile.TemporaryDirectory(prefix=".gallery-", dir=destination.parent) as directory:
        scratch = Path(directory)
        site = scratch / "site"
        sources = site / "sources"
        previews = site / "previews"
        sources.mkdir(parents=True)
        previews.mkdir()
        copied_previews, orphans = copy_previews(root, set(indexed), previews, build_warning)
        orphans.update(set(provenance) - set(indexed))
        if orphans:
            build_warning(f"Remove preview files or provenance for unindexed shaders: {format_keys(orphans)}.")

        bootstrap = [sys.executable, "-I", str(root / "tools/checker_bootstrap.py")]
        if checker_artifact is None:
            prepared = subprocess.check_output([*bootstrap, "prepare"], text=True)
            checker_artifact = Path(json.loads(prepared)["artifactPath"])
            checker_origin = "the prepared cache"
        else:
            checker_origin = "--checker-artifact"
        checker = scratch / "checker.pyz"
        shutil.copyfile(checker_artifact, checker)
        try:
            subprocess.run([*bootstrap, "verify-artifact", "--artifact", str(checker)], check=True)
        except subprocess.CalledProcessError as error:
            raise ValueError(
                f"Could not verify checker from {checker_origin}: {checker_artifact}"
                f" ({process_status(error.returncode)})"
            ) from error

        cards = []
        metadata_by_id = {}

        for shader_id in indexed:
            assembled = sources / f"{shader_id}.metal"
            has_preview = shader_id in copied_previews
            metadata_path = Path("shaders") / shader_id / "metadata.json"
            metadata = read_gallery_metadata(root, metadata_path)
            run_assembly(
                [sys.executable, "-I", str(checker), "assemble", str(root), "shader", shader_id,
                 "--output", str(assembled)],
                shader_id,
            )
            if has_preview:
                published_preview = previews / f"{shader_id}.webp"
                time = None if preview_times is None else preview_times.get(shader_id, DEFAULT_TIME)
                issue = preview_issue(assembled, published_preview, provenance.get(shader_id), time)
                if issue:
                    build_warning(f"{shader_id}: {issue}. Rerender the still.")
            metadata_by_id[shader_id] = metadata
            cards.append(card(metadata, shader_id, has_preview, revision))

        if uncommitted_inputs(root, metadata_by_id):
            build_warning(f"Local shader inputs have uncommitted changes. Shader body links reference {revision}.")

        (site / "index.html").write_text(page(index, cards), encoding="utf-8")
        copy_gallery_assets(root, site)
        replace_site(site, destination, build_warning)

    print(f"Built {len(cards)} shader cards in {destination}")


def discard_unwritable_output(stream):
    # Flush while Ctrl-C can still stop a write blocked on a full pipe. Text from a failed write
    # stays buffered, and its failed flush at exit would make the exit status 120.
    if stream is None:
        return
    try:
        stream.flush()
    except ValueError:
        return
    except OSError:
        with suppress(AttributeError, OSError, ValueError):
            descriptor = stream.fileno()
            devnull = os.open(os.devnull, os.O_WRONLY)
            if devnull != descriptor:
                try:
                    os.dup2(devnull, descriptor)
                finally:
                    os.close(devnull)


def reopen_closed_standard_descriptors():
    # The next file render or a native tool opens would reuse a closed descriptor, so a tool's
    # diagnostics could be written into an output file. Python's own stream stays None.
    for descriptor, flags in ((0, os.O_RDONLY), (1, os.O_WRONLY), (2, os.O_WRONLY)):
        try:
            os.fstat(descriptor)
        except OSError as error:
            if error.errno == errno.EBADF:
                reopen_on_null_device(descriptor, flags)


def reopen_on_null_device(descriptor, flags):
    replacement = os.open(os.devnull, flags)
    if replacement == descriptor:
        # Native tools inherit standard descriptors, and os.open marks new ones close-on-exec.
        os.set_inheritable(descriptor, True)
    else:
        try:
            os.dup2(replacement, descriptor)
        finally:
            os.close(replacement)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest="command", required=True)
    render_command = subcommands.add_parser("render", help="render local WebP stills")
    render_command.add_argument("--shader", action="append", help="render only this indexed ID (repeatable)")
    build_command = subcommands.add_parser("build", help="generate the static gallery in dist/HolodeckShaders")
    build_command.add_argument("--checker-artifact", type=Path, help="use a prepared checker that matches the lock")
    args = parser.parse_args()

    try:
        root = Path(__file__).resolve().parents[1]
        try:
            reopen_closed_standard_descriptors()
            if args.command == "render":
                render(root, read_gallery_index(root), args, cli=True)
                # The stills are installed, so output that cannot be written does not change the status.
                discard_unwritable_output(sys.stdout)
                discard_unwritable_output(sys.stderr)
            else:
                build(root, checker_artifact=args.checker_artifact)
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            # A status line that could not be written stays buffered. Its failed flush at exit would make the
            # exit status 120.
            discard_unwritable_output(sys.stdout)
            try:
                parser.exit(1, f"shader gallery: {error}\n")
            except (OSError, SystemExit):
                # A failed write leaves its text buffered. Newer argparse ignores the error,
                # and older versions raise it.
                discard_unwritable_output(sys.stderr)
                raise SystemExit(1) from None
    except KeyboardInterrupt:
        if args.command == "render":
            # Skip the traceback and final flush of stderr, which could block on a full pipe.
            terminate_by_signal(signal.SIGINT)
        raise


if __name__ == "__main__":
    main()
