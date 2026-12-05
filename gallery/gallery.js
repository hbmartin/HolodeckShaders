const filters = document.querySelector(".filters");
const buttons = filters.querySelectorAll("button");
const grid = document.querySelector(".grid");
const cards = new Map(Array.from(grid.children, (card) => [card.id, card]));
const count = document.querySelector(".count");

filters.hidden = false;

for (const button of buttons) {
  button.addEventListener("click", () => {
    for (const candidate of buttons) {
      candidate.setAttribute("aria-pressed", String(candidate === button));
    }

    const orderedIds = button.dataset.shaders.split(" ").filter(Boolean);
    const visible = new Set(orderedIds);
    for (const [id, card] of cards) {
      card.hidden = !visible.has(id);
    }
    for (const id of orderedIds) {
      grid.append(cards.get(id));
    }

    count.textContent = `${visible.size} ${visible.size === 1 ? "shader" : "shaders"}`;
  });
}
