// Moves the video while a finger slides along the bottom of the trackpad.
(() => {
  if (globalThis.kantpadLoaded) return;
  globalThis.kantpadLoaded = true;

  // A full slide covers the whole video, but never more than this many seconds.
  const LONGEST_SLIDE = 600;
  let drag = null;

  function length(video) {
    if (Number.isFinite(video.duration)) return video.duration;
    return video.seekable.length ? video.seekable.end(video.seekable.length - 1) : 0;
  }

  // Shorts keeps several videos on the page. The one that plays wins, then the one that shows the most.
  function pick() {
    if (document.querySelector(".ad-showing")) return null;
    const shown = (v) => {
      const r = v.getBoundingClientRect();
      const w = Math.min(r.right, innerWidth) - Math.max(r.left, 0);
      const h = Math.min(r.bottom, innerHeight) - Math.max(r.top, 0);
      return Math.max(0, w) * Math.max(0, h);
    };
    return [...document.querySelectorAll("video")]
      .filter((v) => length(v) > 0 && shown(v) > 0)
      .sort((a, b) => a.paused - b.paused || shown(b) - shown(a))[0] || null;
  }

  function report(video, time) {
    chrome.runtime.sendMessage({ type: "status", time, duration: length(video) }).catch(() => {});
  }

  // Asks for a new picture only when the last one has arrived, so the video keeps up with the finger.
  function apply() {
    if (!drag || drag.video.seeking) return;
    if (Math.abs(drag.video.currentTime - drag.time) > 0.03) drag.video.currentTime = drag.time;
  }

  function begin() {
    if (drag) end();
    const video = pick();
    if (!video) return;
    drag = { video, time: video.currentTime, resume: !video.paused };
    video.addEventListener("seeked", apply);
    if (drag.resume) video.pause();
    report(video, drag.time);
  }

  function move(share) {
    if (!drag) return;
    const total = length(drag.video);
    // Stopping just before the end keeps YouTube from jumping to the next video.
    drag.time = Math.max(0, Math.min(total - 0.5, drag.time + share * Math.min(total, LONGEST_SLIDE)));
    apply();
    report(drag.video, drag.time);
  }

  function end() {
    if (!drag) return;
    const { video, time, resume } = drag;
    video.removeEventListener("seeked", apply);
    drag = null;
    if (Math.abs(video.currentTime - time) > 0.03) video.currentTime = time;
    if (resume) video.play().catch(() => {});
  }

  function skip(seconds) {
    const video = pick();
    if (!video) return;
    video.currentTime = Math.max(0, Math.min(length(video) - 0.5, video.currentTime + seconds));
    report(video, video.currentTime);
  }

  chrome.runtime.onMessage.addListener((message) => {
    if (message.type === "begin") begin();
    else if (message.type === "move") move(message.by);
    else if (message.type === "end") end();
    else if (message.type === "skip") skip(message.seconds);
  });
  chrome.runtime.sendMessage({ type: "hello" }).catch(() => {});
})();
