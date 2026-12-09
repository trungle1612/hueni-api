import { Controller } from "@hotwired/stimulus"

// Gửi link (#245): the phone's share sheet (Zalo is in it) where there is one, and Sao chép link. With a zalo value
// (#327, the guest's zalo.me link), a device without a share sheet copies the link and opens that chat to paste it.
export default class extends Controller {
  static targets = ["source", "share", "copy"]
  static values = { zalo: String }

  connect() {
    if (!navigator.share && !this.zaloValue) this.shareTarget.hidden = true
  }

  share() {
    if (navigator.share) return navigator.share({ text: this.sourceTarget.value }).catch(() => {})
    this.copy()
    window.open(this.zaloValue, "_blank", "noopener")
  }

  // No navigator.clipboard in Zalo's webview or over plain http: select the link to copy by hand.
  copy() {
    const done = navigator.clipboard ? navigator.clipboard.writeText(this.sourceTarget.value) : Promise.reject()
    done.then(
      () => { this.copyTarget.textContent = "Đã sao chép" },
      () => { this.sourceTarget.select() }
    )
  }
}
