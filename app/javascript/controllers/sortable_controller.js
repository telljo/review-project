import { Controller } from "@hotwired/stimulus";
import Sortable from 'sortablejs';
import { patch } from "@rails/request.js"

export default class extends Controller {
  connect() {
    const sourceId = this.data.get("source-id");
    const sourceList = document.getElementById(sourceId);

    if (!sourceList) return;

    this.sourceList = sourceList;
    this.updateEmptyState(sourceList);

    this.sortable = Sortable.create(sourceList, {
      animation: 180,
      draggable: ".books__item",
      filter: ".books__menu, .books__menu *",
      fallbackTolerance: 4,
      delay: 150,
      delayOnTouchOnly: true,
      preventOnFilter: false,
      sort: false,
      scroll: true,
      bubbleScroll: true,
      scrollSensitivity: 80,
      scrollSpeed: 18,
      ghostClass: "books__item--ghost",
      chosenClass: "books__item--chosen",
      dragClass: "books__item--dragging",
      group: {
        name:  "shared",
      },
      onStart: this.start.bind(this),
      onMove: this.move.bind(this),
      onEnd: this.end.bind(this)
    })
  }

  disconnect() {
    this.clearDropHover();
    if (this.sortable) this.sortable.destroy();
  }

  start() {
    document.body.dataset.sortingBooks = "true";
    if (this.sourceList) this.sourceList.dataset.dragging = "true";
    this.clearDropHover();
  }

  move(event) {
    if (this.element.closest("#books-sections").dataset.movingBook) return false;
    this.setDropHover(event.to);
    return true;
  }

  // Each shelf paginates independently via Turbo. Read the visible pages
  // when submitting, since a neighbouring shelf may have changed.
  preservePages({ formData }) {
    this.element.closest("#books-sections").querySelectorAll("[data-shelf-page]").forEach(shelf => {
      formData.set(shelf.dataset.shelfSlug + "_page", shelf.dataset.shelfPage);
    });
  }

  async end(event) {
    delete document.body.dataset.sortingBooks;
    if (event.from) delete event.from.dataset.dragging;
    if (event.to) delete event.to.dataset.dragging;
    this.clearDropHover();
    this.updateEmptyState(event.from);
    this.updateEmptyState(event.to);

    if (event.from === event.to) return;

    const sections = this.element.closest("#books-sections");
    // Turbo restores a clone of the page. Cache only the last confirmed state.
    const beforeCache = () => {
      delete sections.dataset.movingBook;
      this.restoreMove(event);
    };
    document.addEventListener("turbo:before-cache", beforeCache);
    sections.dataset.movingBook = "true";
    try {
      const response = await this.saveMove(event);
      if (response.ok && response.isTurboStream) return;
    } catch {
      // A network error needs the same rollback as a rejected move.
    } finally {
      document.removeEventListener("turbo:before-cache", beforeCache);
      delete sections.dataset.movingBook;
    }

    if (!sections.isConnected) return;
    this.restoreMove(event);
    const alert = document.createElement("div");
    alert.className = "flash__message";
    alert.setAttribute("role", "alert");
    alert.dataset.controller = "removals";
    alert.dataset.action = "animationend->removals#remove";
    alert.textContent = "We couldn't confirm the move. Refresh your shelves and try again.";
    document.getElementById("flash").prepend(alert);
  }

  restoreMove({ from, to, item, oldIndex }) {
    if (!from.isConnected || item.parentNode !== to) return;

    from.insertBefore(item, from.children[oldIndex] || null);
    this.updateEmptyState(from);
    this.updateEmptyState(to);
  }

  saveMove(event) {
    const data = new FormData();
    this.preservePages({ formData: data });
    data.set("slug", event.to.dataset.shelfSlug);

    return patch(this.data.get("url").replace(":id", event.item.dataset.id), {
      body: data,
      responseKind: "turbo-stream",
    })
  }

  updateEmptyState(list) {
    if (!list) return;

    const hasBooks = list.querySelector(".books__item") !== null;
    list.classList.toggle("books__grid_layout--empty", !hasBooks);

    const placeholder = list.querySelector(".books__empty_placeholder");
    if (placeholder) placeholder.setAttribute("aria-hidden", hasBooks ? "true" : "false");
  }

  setDropHover(list) {
    this.clearDropHover();

    if (!list || !list.classList.contains("books__grid_layout--empty")) return;

    list.dataset.dropHover = "true";
  }

  clearDropHover() {
    document
      .querySelectorAll(".books__grid_layout[data-drop-hover='true']")
      .forEach((list) => delete list.dataset.dropHover);
  }
}
