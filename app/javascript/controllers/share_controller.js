import { Controller } from "@hotwired/stimulus"

// Gửi link (#245): the phone's share sheet (Zalo is in it) where there is one, and Sao chép link. With a zalo value
// (#327, the guest's zalo.me link) Gửi qua Zalo always copies the link and opens that chat, so it reaches the right guest.
export default class extends Controller {
  static targets = ["source", "share", "copy"]
  static values = { zalo: String }

  connect() {
    if (!navigator.share && !this.zaloValue) this.shareTarget.hidden = true
  }

  share() {
    // Zalo opens only once the link is on the clipboard: the new tab would take the focus the write needs.
    if (this.zaloValue) return this.#copied().then(() => window.open(this.zaloValue, "_blank", "noopener"), () => {})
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
