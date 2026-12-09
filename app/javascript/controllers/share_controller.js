import { Controller } from "@hotwired/stimulus"

// Gửi link (#245): the phone's share sheet (Zalo is in it) where there is one, and Sao chép link.
export default class extends Controller {
  static targets = ["source", "share", "copy"]

  connect() {
    if (!navigator.share) this.shareTarget.hidden = true
  }

  share() {
    // Refused (not dismissed), e.g. in a webview: copy instead.
    navigator.share({ text: this.sourceTarget.value }).catch((error) => { if (error.name !== "AbortError") this.copy() })
  }

  copy() {
    this.#copied().catch(() => {})
  }

  // No navigator.clipboard in Zalo's webview or over plain http: select the link to copy by hand.
  #copied() {
    const done = navigator.clipboard ? navigator.clipboard.writeText(this.sourceTarget.value) : Promise.reject(new Error("no clipboard"))
    return done.then(
      () => { this.copyTarget.textContent = "Đã sao chép" },
      (error) => { this.sourceTarget.select(); throw error }
    )
  }
}
