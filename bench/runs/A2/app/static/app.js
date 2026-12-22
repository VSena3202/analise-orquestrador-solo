"use strict";
// Textos de usuários e do LLM entram no DOM apenas por textContent.

const MAX_CONTENT = 4000;
const $ = (id) => document.getElementById(id);

let chats = [];
let current = null; // chat aberto, com suas mensagens
let opening = null; // id do último chat que se pediu para abrir
const streams = new Map(); // id do chat -> { reply, bubble, controller }

async function api(path, options = {}) {
  const response = await fetch(path, options);
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    const error = new Error(
      typeof body.detail === "string" ? body.detail : `Falha na requisição (${response.status}).`,
    );
    error.status = response.status;
    throw error;
  }
  return response;
}

const post = (path, body, signal) =>
  api(path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal,
  });

function notify(message = "") {
  $("notice").textContent = message;
  $("notice").hidden = !message;
}

// ---------- Renderização ----------

function renderChats() {
  $("chats").replaceChildren(
    ...chats.map((chat) => {
      const item = document.createElement("li");
      item.classList.toggle("active", chat.id === current?.id);
      const open = document.createElement("button");
      open.className = "open";
      open.textContent = open.title = chat.title;
      open.onclick = () => guard(() => openChat(chat.id));
      const remove = document.createElement("button");
      remove.textContent = "×";
      remove.title = "Apagar chat";
      remove.setAttribute("aria-label", `Apagar ${chat.title}`);
      remove.onclick = () => guard(() => deleteChat(chat));
      item.append(open, remove);
      return item;
    }),
  );
}

function addBubble(role, content) {
  const bubble = document.createElement("div");
  bubble.className = `message ${role}`;
  bubble.textContent = content;
  $("messages").append(bubble);
  return bubble;
}

function scrollToEnd() {
  $("messages").scrollTop = $("messages").scrollHeight;
}

function renderCurrent() {
  $("chat-title").textContent = current ? current.title : "Crie ou abra um chat";
  $("composer").hidden = !current;
  $("messages").replaceChildren();
  for (const message of current?.messages ?? []) addBubble(message.role, message.content);
  const stream = streams.get(current?.id);
  if (stream) stream.bubble = addBubble("assistant", stream.reply || "…");
  scrollToEnd();
  updateComposer();
}

function updateComposer() {
  // Conta caracteres como o servidor (pontos de código, não unidades UTF-16).
  const length = [...$("content").value].length;
  const over = length > MAX_CONTENT;
  $("counter").textContent = `${length}/${MAX_CONTENT}`;
  $("counter").classList.toggle("over", over);
  $("send").disabled = over || !$("content").value.trim() || streams.has(current?.id);
}

// ---------- Ações ----------

async function guard(action) {
  notify();
  try {
    await action();
  } catch (error) {
    notify(error.message);
  }
}

async function loadChats() {
  chats = await (await api("/api/chats")).json();
  renderChats();
}

async function openChat(id) {
  opening = id;
  const chat = await (await api(`/api/chats/${id}`)).json();
  if (opening !== id) return; // outro chat foi aberto nesse meio-tempo
  current = chat;
  renderChats();
  renderCurrent();
}

async function createChat() {
  const title = $("title").value;
  if (!title.trim()) throw new Error("Informe um título.");
  const chat = await (await post("/api/chats", { title })).json();
  $("title").value = "";
  await loadChats();
  await openChat(chat.id);
  $("content").focus();
}

async function deleteChat(chat) {
  if (!confirm(`Apagar "${chat.title}"?`)) return;
  await api(`/api/chats/${chat.id}`, { method: "DELETE" });
  streams.get(chat.id)?.controller.abort();
  if (opening === chat.id) opening = null;
  if (current?.id === chat.id) {
    current = null;
    renderCurrent();
  }
  await loadChats();
}

async function* readEvents(response) {
  const reader = response.body.pipeThrough(new TextDecoderStream()).getReader();
  let buffer = "";
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return;
    buffer += value;
    const events = buffer.split("\n\n");
    buffer = events.pop();
    for (const event of events) {
      if (event.startsWith("data:")) yield JSON.parse(event.slice(5));
    }
  }
}

async function sendMessage() {
  const chat = current;
  const content = $("content").value;
  if (!chat || $("send").disabled) return;

  const stream = { reply: "", bubble: null, controller: new AbortController() };
  streams.set(chat.id, stream);
  chat.messages.push({ role: "user", content });
  $("content").value = "";
  renderCurrent();

  let failure = "";
  try {
    const response = await post(
      `/api/chats/${chat.id}/messages`, { content }, stream.controller.signal,
    );
    loadChats().catch(() => {});
    let finished = false;
    for await (const event of readEvents(response)) {
      if (event.error) throw new Error(event.error);
      if (event.done) finished = true;
      if (event.delta) {
        stream.reply += event.delta;
        if (current?.id === chat.id) {
          const box = $("messages");
          const atEnd = box.scrollHeight - box.scrollTop - box.clientHeight < 60;
          stream.bubble.textContent = stream.reply;
          if (atEnd) scrollToEnd();
        }
      }
    }
    if (!finished) throw new Error("A conexão com o servidor caiu.");
  } catch (error) {
    if (stream.controller.signal.aborted) return;
    failure = error.message;
    // A mensagem não foi aceita: devolve o texto para nova tentativa.
    if (error.status && current?.id === chat.id && !$("content").value) $("content").value = content;
  } finally {
    streams.delete(chat.id);
  }

  await loadChats().catch(() => {});
  if (current?.id === chat.id && opening === chat.id) await openChat(chat.id).catch(() => {});
  if (failure) notify(current?.id === chat.id ? failure : `${chat.title}: ${failure}`);
  updateComposer();
}

// ---------- Eventos ----------

$("new-chat").onsubmit = (event) => {
  event.preventDefault();
  guard(createChat);
};
$("composer").onsubmit = (event) => {
  event.preventDefault();
  guard(sendMessage);
};
$("content").oninput = updateComposer;
$("content").onkeydown = (event) => {
  if (event.key === "Enter" && !event.shiftKey && !event.isComposing) {
    event.preventDefault();
    $("composer").requestSubmit();
  }
};

guard(loadChats);
