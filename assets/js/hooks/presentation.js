/**
 * A hook for the slides presentation view.
 *
 * Handles presentation keyboard shortcuts, ignoring key presses inside
 * editable elements (such as Kino input widgets), and toggles
 * fullscreen, which must happen client-side within the user gesture.
 *
 * ## Children
 *
 *   * `[data-el-fullscreen]` - a button toggling fullscreen mode
 */
const Presentation = {
  mounted() {
    this.handleKeydown = (event) => {
      if (event.target.closest("input, textarea, select, [contenteditable]")) {
        return;
      }

      if (event.key === "f") {
        this.toggleFullscreen();
        return;
      }

      if (
        event.key === " " ||
        event.key === "PageDown" ||
        event.key === "PageUp"
      ) {
        event.preventDefault();
      }

      this.pushEvent("keydown", { key: event.key });
    };

    window.addEventListener("keydown", this.handleKeydown);

    this.el
      .querySelector("[data-el-fullscreen]")
      ?.addEventListener("click", () => this.toggleFullscreen());
  },

  destroyed() {
    window.removeEventListener("keydown", this.handleKeydown);
  },

  toggleFullscreen() {
    if (document.fullscreenElement) {
      document.exitFullscreen();
    } else {
      this.el.requestFullscreen();
    }
  },
};

export default Presentation;
