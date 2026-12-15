import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="dropdown"
export default class extends Controller {
  static targets = ["menu", "checkbox", "button"]

  connect() {
    this.setExpanded(this.isOpen());
  }

  toggle() {
    if (!this.hasMenuTarget) return;

    if (this.isOpen()) {
      this.closeMenu();
    } else {
      this.openMenu();
    }
  }

  close() {
    this.closeMenu();
  }

  hide(event) {
    if (!this.hasMenuTarget) return;

    if (!this.element.contains(event.target)) {
      this.closeMenu();
    }
  }

  openMenu() {
    this.menuTarget.classList.add('toggled');
    this.syncCheckbox(true);
    this.setExpanded(true);
  }

  closeMenu() {
    this.menuTarget.classList.remove('toggled');
    this.syncCheckbox(false);
    this.setExpanded(false);
  }

  syncCheckbox(expanded) {
    if (this.hasCheckboxTarget) {
      this.checkboxTarget.checked = expanded;
    }
  }

  setExpanded(expanded) {
    if (this.hasButtonTarget) {
      this.buttonTarget.setAttribute("aria-expanded", expanded ? "true" : "false");
    }
  }

  isOpen() {
    return this.hasMenuTarget && this.menuTarget.classList.contains("toggled");
  }
}
