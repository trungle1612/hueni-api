import { Controller } from "@hotwired/stimulus"

// Trang thông tin cho khách (#327, #332): Sao chép the link, or the Lời nhắn with it, and send it by Zalo (always the
// guest's chat), Tin nhắn or the phone's share sheet. Each way tells the server once that it went out (Đã gửi): best
// effort, nobody knows the message was sent. No sentUrl = already marked.
export default class extends Controller {
  static targets = ["link", "message", "copy", "status", "note", "qr"]
  static values = { zalo: String, phone: String, sentUrl: String }

  copy() {
    this.#copied(this.linkTarget.value).then(() => { this.copyTarget.textContent = "Đã sao chép" }, () => this.linkTarget.select())
  }

  copyMessage() {
    this.#copied(this.#message()).then(() => this.#note("Đã sao chép lời nhắn kèm link."), () => this.#notCopied())
  }

  // Zalo opens only once the text is on the clipboard: the new tab would take the focus the write needs.
  // From the sheet (message param) it carries the Lời nhắn, from the panel the link alone.
  zalo({ params: { message } }) {
    this.#copied(message ? this.#message() : this.linkTarget.value).then(
      () => window.open(this.zaloValue, "_blank", "noopener"),
      () => (message ? this.#notCopied() : this.linkTarget.select())
    )
  }

  // Tin nhắn: the SMS app at the guest's number with the Lời nhắn typed in. Older iOS reads only &body=.
  sms({ currentTarget }) {
    const join = /iPhone|iPad|iPod/.test(navigator.userAgent) ? "&" : "?"
    currentTarget.href = `sms:${this.phoneValue}${join}body=${encodeURIComponent(this.#message())}`
    this.#sent()
  }

  // App khác: the phone's share sheet. None, or refused (not dismissed) as in a webview: copy the Lời nhắn instead.
  share() {
    const text = this.#message()
    const fallback = () => this.#copied(text).then(() => this.#note("Máy này không có menu chia sẻ. Đã sao chép lời nhắn kèm link."), () => this.#notCopied())
    if (!navigator.share) return fallback()
    this.#sent()
    navigator.share({ text }).catch((error) => { if (error.name !== "AbortError") fallback() })
  }

  qr({ currentTarget }) {
    this.qrTarget.hidden = !this.qrTarget.hidden
    currentTarget.setAttribute("aria-pressed", !this.qrTarget.hidden)
  }

  // The edited Lời nhắn, with the link put back if it was deleted.
  #message() {
    const text = this.messageTarget.value.trim()
    const link = this.linkTarget.value
    return text.includes(link) ? text : `${text} ${link}`.trim()
  }

  // No navigator.clipboard in Zalo's webview or over plain http.
  #copied(text) {
    const done = navigator.clipboard ? navigator.clipboard.writeText(text) : Promise.reject(new Error("no clipboard"))
    return done.then(() => this.#sent())
  }

  #notCopied() {
    this.#note("Không sao chép được. Chọn lời nhắn để chép tay.")
    this.messageTarget.select()
  }

  #note(text) {
    this.noteTarget.textContent = text
  }

  // Shown as Đã gửi only once the server saved it; a refusal or a lost request leaves Chưa gửi to try again.
  #sent() {
    const url = this.sentUrlValue
    if (!url || this.sending) return
    this.sending = true
    fetch(url, { method: "POST", headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content } })
      .then((response) => {
        if (!response.ok) throw new Error(response.status)
        this.sentUrlValue = ""
        if (this.hasStatusTarget) this.statusTarget.textContent = "Đã gửi · khách chưa mở"
      })
      .catch(() => {})
      .finally(() => { this.sending = false })
  }
}
