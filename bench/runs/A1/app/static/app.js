"use strict";
// Títulos e mensagens entram na página somente por textContent, nunca como HTML.

const MAX_CONTENT = 4000;
const $ = (id) => document.getElementById(id);

let currentId = null;
let openSeq = 0; // descarta respostas de aberturas já superadas
const streams = new Map(); // chatId -> { text, abort }: gerações em andamento
const notices = new Map(); // chatId -> último erro
const drafts = new Map(); // chatId -> texto ainda não enviado

async function api(path, options = {}) {
  let response;
  try {
    response = await fetch(path, options);
  } catch (error) {
    if (error.name === "AbortError") throw error;
    throw new Error("Não foi possível falar com o servidor.");
  }
  if (response.ok) return response;
  const body = await response.json().catch(() => ({}));
  throw new Error(typeof body.detail === "string" ? body.detail : `Pedido inválido (HTTP ${response.status}).`);
}

const post = (path, body, signal) =>
  api(path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal,
  });

function showNotice(text) {
  $("notice").textContent = text || "";
  $("notice").hidden = !text;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  node.className = className;
  node.textContent = text;
  return node;
}

async function refreshList() {
  const chats = await (await api("/api/chats")).json();
  $("chats").replaceChildren(
    ...chats.map((chat) => {
      const item = element("li", chat.id === currentId ? "current" : "", "");
      item.dataset.id = chat.id;
      const open = element("button", "open", chat.title);
      open.title = chat.title;
      open.onclick = () => guard(openChat(chat.id));
      const remove = element("button", "delete", "×");
      remove.title = "Apagar";
      remove.setAttribute("aria-label", `Apagar ${chat.title}`);
      remove.onclick = () => guard(deleteChat(chat));
      item.append(open, remove);
      return item;
    }),
  );
}

function updateComposer() {
  const length = [...$("content").value].length; // caracteres, como o servidor conta
  $("counter").textContent = `${length}/${MAX_CONTENT}`;
  $("counter").classList.toggle("over", length > MAX_CONTENT);
  $("send").disabled =
    streams.has(currentId) || length > MAX_CONTENT || !$("content").value.trim();
}

function renderLive(id) {
  if (id !== currentId) return;
  const box = $("messages");
  const atBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 60;
  let live = $("live");
  if (!live) {
    live = element("div", "message assistant", "");
    live.id = "live";
    box.append(live);
  }
  const text = streams.get(id).text;
  live.textContent = text || "Gerando…";
  live.classList.toggle("waiting", !text);
  if (atBottom) box.scrollTop = box.scrollHeight;
}

async function openChat(id) {
  const seq = ++openSeq;
  const chat = await (await api(`/api/chats/${id}`)).json();
  if (seq !== openSeq) return;
  if (id !== currentId) {
    currentId = id;
    $("content").value = drafts.get(id) || "";
  }
  $("chat-title").textContent = chat.title;
  $("messages").replaceChildren(
    ...chat.messages.map((m) => element("div", `message ${m.role}`, m.content)),
  );
  $("composer").hidden = false;
  if (streams.has(id)) renderLive(id);
  $("messages").scrollTop = $("messages").scrollHeight;
  showNotice(notices.get(id));
  updateComposer();
  for (const item of $("chats").children) {
    item.classList.toggle("current", Number(item.dataset.id) === id);
  }
}

async function deleteChat(chat) {
  if (!confirm(`Apagar "${chat.title}" e suas mensagens?`)) return;
  await api(`/api/chats/${chat.id}`, { method: "DELETE" });
  streams.get(chat.id)?.abort.abort();
  for (const map of [streams, notices, drafts]) map.delete(chat.id);
  if (currentId === chat.id) {
    currentId = null;
    openSeq++;
    $("chat-title").textContent = "Crie ou escolha um chat";
    $("messages").replaceChildren();
    $("composer").hidden = true;
    showNotice("");
  }
  await refreshList();
}

async function* readEvents(response) {
  const reader = response.body.pipeThrough(new TextDecoderStream()).getReader();
  let buffer = "";
  for (;;) {
    const { value, done } = await reader.read();
    if (done) return;
    const events = (buffer + value).split("\n\n");
    buffer = events.pop();
    for (const event of events) yield JSON.parse(event.slice("data: ".length));
  }
}

async function sendMessage() {
  const id = currentId;
  const content = $("content").value;
  const stream = { text: "", abort: new AbortController() };
  streams.set(id, stream);
  notices.delete(id);
  showNotice("");
  updateComposer();

  let failure = "A conexão caiu antes do fim da resposta.";
  try {
    const response = await post(`/api/chats/${id}/messages`, { content }, stream.abort.signal);
    // A mensagem foi aceita e salva; recarrega para mostrá-la.
    drafts.delete(id);
    if (id === currentId) {
      $("content").value = "";
      guard(openChat(id));
    }
    guard(refreshList());
    for await (const event of readEvents(response)) {
      if (event.delta) {
        stream.text += event.delta;
        renderLive(id);
      }
      if (event.error) failure = event.error;
      if (event.done) failure = null;
    }
  } catch (error) {
    if (stream.abort.signal.aborted) return; // chat apagado
    if (error.message && !(error instanceof TypeError)) failure = error.message;
  }
  if (streams.get(id) !== stream) return;
  streams.delete(id);
  if (failure) notices.set(id, failure);
  if (id === currentId) {
    showNotice(failure);
    updateComposer();
    await openChat(id);
  }
  await refreshList();
}

function guard(promise) {
  promise.catch((error) => showNotice(error.message));
}

$("new-chat").onsubmit = (event) => {
  event.preventDefault();
  const title = $("title").value;
  if (!title.trim()) return;
  guard(
    (async () => {
      const chat = await (await post("/api/chats", { title })).json();
      $("title").value = "";
      await openChat(chat.id);
      await refreshList();
      $("content").focus();
    })(),
  );
};

$("composer").onsubmit = (event) => {
  event.preventDefault();
  updateComposer();
  if (!$("send").disabled) guard(sendMessage());
};

$("content").oninput = () => {
  drafts.set(currentId, $("content").value);
  updateComposer();
};

$("content").onkeydown = (event) => {
  if (event.key === "Enter" && !event.shiftKey && !event.isComposing) {
    event.preventDefault();
    $("composer").requestSubmit();
  }
};

guard(refreshList());
