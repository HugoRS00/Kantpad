// Passes messages between the Kantpad app and the YouTube tab in front. Nothing is stored or sent anywhere else.
let port = null;
let target = null;
let queue = Promise.resolve();

function connect() {
  if (port) return;
  port = chrome.runtime.connectNative("local.kantpad");
  port.onMessage.addListener((message) => {
    // One at a time, so a move never overtakes the begin before it.
    queue = queue.then(() => fromApp(message)).catch(() => {});
  });
  port.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    port = null;
    // The video must not stay paused if the app goes away halfway through.
    if (target !== null) toTab({ type: "end" });
    target = null;
  });
}

async function fromApp(message) {
  if (message.type === "begin" || message.type === "skip") {
    // Every Chrome profile gets the message. Only the one in front answers.
    const window = await chrome.windows.getLastFocused();
    const [tab] = window.focused ? await chrome.tabs.query({ active: true, windowId: window.id }) : [];
    target = tab ? tab.id : null;
  }
  if (target === null) return;
  await toTab(message);
  if (message.type === "end" || message.type === "skip") target = null;
}

function toTab(message) {
  // Rejects on pages that are not YouTube, which is fine.
  return chrome.tabs.sendMessage(target, message).catch(() => {});
}

chrome.runtime.onMessage.addListener((message) => {
  connect();
  if (message.type === "status" && port) port.postMessage(message);
});

chrome.runtime.onStartup.addListener(connect);
chrome.alarms.onAlarm.addListener(connect);
chrome.runtime.onInstalled.addListener(async () => {
  chrome.alarms.create("connect", { periodInMinutes: 1 });
  // Tabs that were already open work at once, without a reload.
  for (const tab of await chrome.tabs.query({ url: "https://*.youtube.com/*" })) {
    chrome.scripting.executeScript({ target: { tabId: tab.id, allFrames: true }, files: ["video.js"] }).catch(() => {});
  }
});
connect();
