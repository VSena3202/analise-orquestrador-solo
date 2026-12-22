// Títulos e mensagens entram na página só por textContent: nunca viram HTML.
const MAX_CONTENT = 4000;
const $ = (id) => document.getElementById(id);

let chats = [];
let currentId = null;
let openRequest = 0;
const streams = new Map(); // id do chat -> { text, controller } da resposta em andamento
const errors = new Map(); // id do chat -> último erro de envio
const drafts = new Map(); // id do chat -> texto ainda não enviado

async function api(path, options = {}) {
  let response;
  try {
    response = await fetch(path, {
      ...options,
      headers: options.body ? { "Content-Type": "application/json" } : {},
    });
  } catch (error) {
    if (error.name === "AbortError") throw error;
    throw new Error("Sem conexão com o servidor.");
  }
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    const detail = typeof body.detail === "string" ? body.detail : `Erro ${response.status}`;
    throw Object.assign(new Error(detail), { status: response.status });
  }
  return response;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  node.className = className;
  node.textContent = text;
  return node;
}

function notify(text) {
  $("notice").textContent = text || "";
  $("notice").hidden = !text;
}

function renderChats() {
  const items = chats.map((chat) => {
    const item = element("li", chat.id === currentId ? "current" : "", "");
    const open = element("button", "open", chat.title);
    open.title = chat.title;
    if (chat.id === currentId) open.setAttribute("aria-current", "true");
    open.onclick = () => openChat(chat.id);
    const remove = element("button", "delete", "✕");
    remove.title = "Apagar";
    remove.setAttribute("aria-label", `Apagar ${chat.title}`);
    remove.onclick = () => deleteChat(chat);
    item.append(open, remove);
    return item;
  });
  $("chats").replaceChildren(...(items.length ? items : [element("li", "empty", "Nenhum chat ainda.")]));
}

function updateComposer() {
  const length = [...$("content").value].length; // conta como o servidor, por code point
  $("counter").textContent = `${length}/${MAX_CONTENT}`;
  $("counter").classList.toggle("over", length > MAX_CONTENT);
  $("send").disabled =
    !$("content").value.trim() || length > MAX_CONTENT || streams.has(currentId);
}

function updateLive() {
  const stream = streams.get(currentId);
  if (!stream) return;
  const log = $("messages");
  const atBottom = log.scrollHeight - log.scrollTop - log.clientHeight < 60;
  let live = $("live");
  if (!live) {
    live = element("div", "", "");
    live.id = "live";
    log.append(live);
  }
  live.className = `message assistant${stream.text ? "" : " waiting"}`;
  live.textContent = stream.text || "Pensando…";
  if (atBottom) log.scrollTop = log.scrollHeight;
}

async function loadChats() {
  try {
    chats = await (await api("/api/chats")).json();
    renderChats();
  } catch (error) {
    notify(error.message);
  }
}

function closeChat() {
  openRequest++;
  currentId = null;
  $("heading").textContent = "Crie ou escolha um chat";
  $("messages").replaceChildren();
  $("composer").hidden = true;
  notify("");
  renderChats();
}

async function openChat(id) {
  const request = ++openRequest;
  let chat;
  try {
    chat = await (await api(`/api/chats/${id}`)).json();
  } catch (error) {
    if (request !== openRequest) return;
    if (error.status === 404) {
      if (id === currentId) closeChat();
      await loadChats();
    }
    notify(error.message);
    return;
  }
  if (request !== openRequest) return; // outro chat foi aberto nesse meio-tempo

  if (id !== currentId) {
    currentId = id;
    $("content").value = drafts.get(id) || "";
  }
  $("heading").textContent = chat.title;
  $("messages").replaceChildren(
    ...chat.messages.map((m) => element("div", `message ${m.role}`, m.content)),
  );
  $("composer").hidden = false;
  updateLive();
  $("messages").scrollTop = $("messages").scrollHeight;
  notify(errors.get(id));
  updateComposer();
  renderChats();
}

async function deleteChat(chat) {
  if (!confirm(`Apagar "${chat.title}" e suas mensagens?`)) return;
  try {
    await api(`/api/chats/${chat.id}`, { method: "DELETE" });
  } catch (error) {
    if (error.status !== 404) return notify(error.message);
  }
  streams.get(chat.id)?.controller.abort();
  errors.delete(chat.id);
  drafts.delete(chat.id);
  if (chat.id === currentId) closeChat();
  await loadChats();
}

async function* readEvents(response) {
  const reader = response.body.pipeThrough(new TextDecoderStream()).getReader();
  let buffer = "";
  while (true) {
    const { done, value } = await reader.read();
    if (done) return;
    buffer += value;
    const events = buffer.split("\n\n");
    buffer = events.pop();
    for (const event of events) {
      if (event.startsWith("data: ")) yield JSON.parse(event.slice(6));
    }
  }
}

async function sendMessage() {
  const id = currentId;
  const content = $("content").value;
  const stream = { text: "", controller: new AbortController() };
  streams.set(id, stream);
  errors.delete(id);
  notify("");
  updateComposer();
  try {
    const response = await api(`/api/chats/${id}/messages`, {
      method: "POST",
      body: JSON.stringify({ content }),
      signal: stream.controller.signal,
    });
    // Aceita pelo servidor: só agora sai do campo de texto.
    if (drafts.get(id) === content) drafts.delete(id);
    if (id === currentId) {
      if ($("content").value === content) $("content").value = "";
      updateComposer();
      await openChat(id);
    }
    loadChats();

    let finished = false;
    for await (const event of readEvents(response)) {
      if (event.error) throw new Error(event.error);
      if (event.done) finished = true;
      if (event.delta) {
        stream.text += event.delta;
        if (id === currentId) updateLive();
      }
    }
    if (!finished) throw new Error("A conexão caiu antes do fim da resposta.");
  } catch (error) {
    if (stream.controller.signal.aborted) return; // chat apagado
    errors.set(id, error instanceof TypeError ? "A conexão com o servidor caiu." : error.message);
  } finally {
    streams.delete(id);
  }
  if (id === currentId) {
    notify(errors.get(id));
    updateComposer();
    await openChat(id); // mostra exatamente o que ficou gravado
  }
  loadChats();
}

$("new-chat").addEventListener("submit", async (event) => {
  event.preventDefault();
  const title = $("title").value.trim();
  if (!title) return;
  try {
    const chat = await (await api("/api/chats", { method: "POST", body: JSON.stringify({ title }) })).json();
    $("title").value = "";
    await loadChats();
    await openChat(chat.id);
    $("content").focus();
  } catch (error) {
    notify(error.message);
  }
});

$("composer").addEventListener("submit", (event) => {
  event.preventDefault();
  if (!$("send").disabled) sendMessage();
});

$("content").addEventListener("input", () => {
  drafts.set(currentId, $("content").value);
  updateComposer();
});

$("content").addEventListener("keydown", (event) => {
  if (event.key === "Enter" && !event.shiftKey && !event.isComposing) {
    event.preventDefault();
    $("composer").requestSubmit();
  }
});

closeChat();
loadChats();
