"use strict";

(function () {
  const NETWORK_MESSAGE = "Erro de conexão com o servidor. Verifique sua rede e tente novamente.";
  const SCROLL_TOLERANCE_PX = 40;

  const el = {
    newChatForm: document.getElementById("new-chat-form"),
    newChatTitle: document.getElementById("new-chat-title"),
    chatsStatus: document.getElementById("chats-status"),
    chatList: document.getElementById("chat-list"),
    errorBox: document.getElementById("error-box"),
    placeholder: document.getElementById("placeholder"),
    chatView: document.getElementById("chat-view"),
    chatHeading: document.getElementById("chat-title"),
    messages: document.getElementById("messages"),
    composer: document.getElementById("composer"),
    input: document.getElementById("message-input"),
    sendBtn: document.getElementById("send-btn"),
  };

  // chats: lista na ordem do servidor.
  // generations: chatId -> { userText, partial, streaming, controller, bubble, userBubble, deleting, stale }
  // chatsSeq / openSeq: descartam respostas atrasadas de listagens e aberturas antigas.
  // loadingId: chat cujo GET de abertura está em voo. drafts: chatId -> texto não enviado.
  const state = {
    chats: [],
    activeId: null,
    generations: new Map(),
    drafts: new Map(),
    loadingId: null,
    chatsSeq: 0,
    openSeq: 0,
  };

  class ApiError extends Error {
    constructor(status, message) {
      super(message);
      this.name = "ApiError";
      this.status = status;
    }
  }

  class StreamError extends Error {
    constructor(message) {
      super(message);
      this.name = "StreamError";
    }
  }

  // ---------- utilidades ----------

  function showError(message) {
    el.errorBox.textContent = message || "";
    el.errorBox.hidden = !message;
  }

  async function readErrorMessage(res, fallback) {
    try {
      const data = await res.json();
      if (data && typeof data.detail === "string" && data.detail.trim()) {
        return data.detail;
      }
    } catch (_) {
      // resposta sem JSON: usa o texto padrão
    }
    return fallback;
  }

  async function requestJson(url, fallback, options) {
    const init = Object.assign({}, options || {});
    init.headers = Object.assign({ Accept: "application/json" }, init.headers || {});
    const res = await fetch(url, init);
    if (!res.ok) {
      throw new ApiError(res.status, await readErrorMessage(res, fallback));
    }
    return res.json();
  }

  function errorText(err, fallback) {
    if (err instanceof ApiError || err instanceof StreamError) return err.message;
    if (err instanceof TypeError) return NETWORK_MESSAGE; // falha de fetch/leitura
    return fallback;
  }

  function titleOf(id) {
    const chat = state.chats.find((c) => c.id === id);
    return chat && chat.title ? chat.title : "Sem título";
  }

  // Rascunho vazio não ocupa o Map.
  function saveDraft(chatId, text) {
    if (text) state.drafts.set(chatId, text);
    else state.drafts.delete(chatId);
  }

  function isNearBottom() {
    const m = el.messages;
    return m.scrollHeight - m.scrollTop - m.clientHeight <= SCROLL_TOLERANCE_PX;
  }

  // Rola para o fim somente se o usuário já estava no fim antes da mudança.
  function changeKeepingScroll(change) {
    const wasAtBottom = isNearBottom();
    change();
    if (wasAtBottom) el.messages.scrollTop = el.messages.scrollHeight;
  }

  // ---------- mensagens ----------

  function createBubble(role, text) {
    const isUser = role === "user";
    const wrap = document.createElement("article");
    wrap.className = "msg " + (isUser ? "msg-user" : "msg-assistant");
    wrap.setAttribute("aria-label", isUser ? "Sua mensagem" : "Resposta do assistente");

    const label = document.createElement("div");
    label.className = "msg-role";
    label.textContent = isUser ? "Você" : "Assistente";

    const body = document.createElement("div");
    body.className = "msg-content";
    body.textContent = text;

    wrap.append(label, body);
    return { wrap: wrap, body: body };
  }

  function appendBubble(role, text) {
    const note = el.messages.querySelector(".empty-note");
    if (note) note.remove();
    const bubble = createBubble(role, text);
    el.messages.append(bubble.wrap);
    return bubble;
  }

  function showEmptyNote(text) {
    const p = document.createElement("p");
    p.className = "empty-note";
    p.textContent = text;
    el.messages.append(p);
  }

  function startStreamingBubble(gen) {
    gen.bubble = appendBubble("assistant", gen.partial);
    gen.bubble.body.setAttribute("aria-busy", "true");
  }

  // ---------- listas ----------

  function renderChatList() {
    el.chatList.replaceChildren();

    for (const chat of state.chats) {
      const title = chat.title || "Sem título";
      const isActive = chat.id === state.activeId;

      const li = document.createElement("li");
      li.className = "chat-item" + (isActive ? " is-active" : "");

      const select = document.createElement("button");
      select.type = "button";
      select.className = "chat-select";
      if (isActive) select.setAttribute("aria-current", "true");
      select.addEventListener("click", () => openChat(chat.id));

      const titleSpan = document.createElement("span");
      titleSpan.className = "chat-title";
      titleSpan.textContent = title;
      select.append(titleSpan);

      if (state.generations.has(chat.id)) {
        const badge = document.createElement("span");
        badge.className = "badge";
        badge.textContent = "gerando…";
        select.append(badge);
      }

      const del = document.createElement("button");
      del.type = "button";
      del.className = "chat-delete";
      del.textContent = "×";
      del.title = "Apagar chat";
      del.setAttribute("aria-label", "Apagar chat " + title);
      del.addEventListener("click", () => deleteChat(chat.id));

      li.append(select, del);
      el.chatList.append(li);
    }

    el.chatsStatus.textContent = state.chats.length ? "" : "Nenhum chat ainda. Crie um acima.";
  }

  async function loadChats() {
    const seq = ++state.chatsSeq;
    try {
      const chats = await requestJson("/api/chats", "Não foi possível carregar os chats.");
      if (seq !== state.chatsSeq) return;
      state.chats = Array.isArray(chats) ? chats : [];
      renderChatList();
    } catch (err) {
      if (seq !== state.chatsSeq) return;
      showError(errorText(err, "Não foi possível carregar os chats."));
    }
  }

  // ---------- estado do composer ----------

  function updateComposer() {
    const hasChat = state.activeId !== null;
    const busy = hasChat && state.generations.has(state.activeId);
    el.input.disabled = !hasChat;
    el.sendBtn.disabled = !hasChat || busy;
    el.sendBtn.textContent = busy ? "Gerando…" : "Enviar";
  }

  function closeActiveChat() {
    if (state.activeId !== null) state.drafts.delete(state.activeId);
    state.activeId = null;
    state.openSeq++; // invalida GETs em voo
    state.loadingId = null;
    el.messages.replaceChildren();
    el.chatHeading.textContent = "";
    el.input.value = "";
    el.chatView.hidden = true;
    el.placeholder.hidden = false;
    renderChatList();
    updateComposer();
  }

  // ---------- abrir chat ----------

  function renderConversation(chat) {
    const id = state.activeId;
    el.chatHeading.textContent = chat.title || "Sem título";
    el.messages.replaceChildren();

    const serverMessages = Array.isArray(chat.messages) ? chat.messages : [];
    for (const m of serverMessages) {
      el.messages.append(createBubble(m.role, m.content).wrap);
    }

    const gen = state.generations.get(id);
    if (gen) {
      // Se o GET ainda não trouxe a mensagem do usuário, mostra a versão local (sem duplicar).
      const last = serverMessages[serverMessages.length - 1];
      const serverHasUser =
        !!last &&
        last.role === "user" &&
        typeof last.content === "string" &&
        last.content.trim() === gen.userText.trim();
      // GET já trouxe a resposta final: a geração em curso será recarregada ao terminar.
      if (gen.streaming && last && last.role === "assistant") gen.stale = true;
      gen.userBubble = serverHasUser ? null : appendBubble("user", gen.userText);
      gen.bubble = null;
      if (gen.streaming) startStreamingBubble(gen);
    } else if (serverMessages.length === 0) {
      showEmptyNote("Esta conversa ainda não tem mensagens. Escreva abaixo para começar.");
    }

    el.messages.scrollTop = el.messages.scrollHeight;
    renderChatList();
    updateComposer();
  }

  async function openChat(id) {
    const seq = ++state.openSeq;
    if (id !== state.activeId) {
      // troca de chat: guarda o rascunho do anterior e carrega o do novo
      if (state.activeId !== null) saveDraft(state.activeId, el.input.value);
      el.input.value = state.drafts.get(id) || "";
    }
    state.activeId = id;
    state.loadingId = id;
    showError("");
    el.placeholder.hidden = true;
    el.chatView.hidden = false;
    el.chatHeading.textContent = titleOf(id);
    el.messages.replaceChildren();
    showEmptyNote("Carregando mensagens…");
    renderChatList();
    updateComposer();

    try {
      const chat = await requestJson("/api/chats/" + id, "Não foi possível abrir o chat.");
      if (seq !== state.openSeq) return;
      state.loadingId = null;
      renderConversation(chat);
    } catch (err) {
      if (seq !== state.openSeq) return;
      state.loadingId = null;
      if (err instanceof ApiError && err.status === 404) {
        closeActiveChat();
        showError("Este chat não existe mais.");
        loadChats();
        return;
      }
      showError(errorText(err, "Não foi possível abrir o chat."));
    }
  }

  // ---------- criar e apagar ----------

  el.newChatForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    const title = el.newChatTitle.value.trim();
    if (!title) {
      showError("Digite um título para o novo chat.");
      el.newChatTitle.focus();
      return;
    }
    showError("");
    try {
      const chat = await requestJson("/api/chats", "Não foi possível criar o chat.", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ title: title }),
      });
      el.newChatTitle.value = "";
      if (!state.chats.some((c) => c.id === chat.id)) state.chats.unshift(chat);
      await loadChats();
      openChat(chat.id);
    } catch (err) {
      showError(errorText(err, "Não foi possível criar o chat."));
    }
  });

  async function deleteChat(id) {
    if (!window.confirm("Apagar este chat? Esta ação não pode ser desfeita.")) return;
    showError("");
    const gen = state.generations.get(id);
    if (gen) gen.deleting = true; // o servidor encerra o stream com erro antes de responder ao DELETE
    try {
      const res = await fetch("/api/chats/" + id, { method: "DELETE" });
      if (!res.ok && res.status !== 404) {
        throw new ApiError(res.status, await readErrorMessage(res, "Não foi possível apagar o chat."));
      }
    } catch (err) {
      if (gen) {
        gen.deleting = false;
        // a geração pode ter terminado enquanto o DELETE estava em voo: recarrega a versão do servidor
        if (state.generations.get(id) !== gen && state.activeId === id) openChat(id);
      }
      showError(errorText(err, "Não foi possível apagar o chat."));
      return;
    }

    state.drafts.delete(id);
    const current = state.generations.get(id);
    if (current) {
      state.generations.delete(id);
      current.controller.abort(); // o envio abortado é ignorado silenciosamente
    }
    state.chats = state.chats.filter((c) => c.id !== id);
    if (state.activeId === id) closeActiveChat();
    renderChatList();
    loadChats();
  }

  // ---------- envio e streaming ----------

  function sendFallback(status) {
    if (status === 409) return "Este chat já está gerando uma resposta. Aguarde terminar.";
    if (status === 404) return "Este chat não existe mais.";
    if (status === 422) return "Mensagem inválida. Verifique o texto (máximo de 4000 caracteres).";
    return "Não foi possível enviar a mensagem.";
  }

  function handleEventBlock(block, chatId, gen) {
    const dataLines = [];
    for (const line of block.split("\n")) {
      if (line.startsWith("data:")) {
        dataLines.push(line.slice(5).replace(/^ /, ""));
      }
    }
    if (dataLines.length === 0) return false;

    let event;
    try {
      event = JSON.parse(dataLines.join("\n"));
    } catch (_) {
      throw new StreamError("Resposta inválida recebida do servidor.");
    }
    if (!event || typeof event !== "object") return false;

    if ("error" in event) {
      throw new StreamError(
        typeof event.error === "string" && event.error ? event.error : "Erro ao gerar a resposta."
      );
    }
    if (event.done === true) return true;
    if (typeof event.delta === "string") appendDelta(chatId, gen, event.delta);
    return false;
  }

  function appendDelta(chatId, gen, delta) {
    if (state.generations.get(chatId) !== gen) return;
    gen.partial += delta;
    const bubble = gen.bubble;
    if (bubble && bubble.body.isConnected && chatId === state.activeId) {
      changeKeepingScroll(() => {
        bubble.body.textContent = gen.partial;
      });
    }
  }

  async function consumeStream(res, chatId, gen) {
    if (!res.body || typeof res.body.getReader !== "function") {
      throw new StreamError("O servidor não enviou a resposta em fluxo.");
    }
    const reader = res.body.getReader();
    const decoder = new TextDecoder("utf-8");
    let buffer = "";
    let finished = false;

    const drain = () => {
      let end = buffer.indexOf("\n\n");
      while (end !== -1 && !finished) {
        const block = buffer.slice(0, end);
        buffer = buffer.slice(end + 2);
        finished = handleEventBlock(block, chatId, gen);
        end = buffer.indexOf("\n\n");
      }
    };

    while (!finished) {
      const chunk = await reader.read();
      if (chunk.done) break;
      buffer = (buffer + decoder.decode(chunk.value, { stream: true })).replace(/\r\n/g, "\n");
      drain();
    }
    if (!finished) {
      buffer = (buffer + decoder.decode() + "\n\n").replace(/\r\n/g, "\n");
      drain();
    }
    if (!finished) {
      throw new StreamError("Conexão interrompida antes do fim da resposta. Tente novamente.");
    }
    reader.cancel().catch(() => {});
  }

  function finishGeneration(chatId, gen) {
    if (state.generations.get(chatId) === gen) state.generations.delete(chatId);
    if (gen.bubble) gen.bubble.body.removeAttribute("aria-busy");
    renderChatList();
    updateComposer();
  }

  // restoreText: falha antes do stream (o texto do usuário volta ao campo).
  function failGeneration(chatId, gen, message, restoreText) {
    finishGeneration(chatId, gen);
    // Apagar durante a geração: o erro do stream é esperado e não deve aparecer.
    if (gen.deleting) return;
    if (chatId === state.activeId) {
      if (gen.bubble) gen.bubble.wrap.remove();
      if (restoreText) {
        if (gen.userBubble) gen.userBubble.wrap.remove();
        if (!el.input.value) el.input.value = gen.userText;
        updateComposer();
      }
      // Falha após o início do stream: recarrega a versão do servidor (openChat limpa o erro).
      if (gen.streaming && (state.loadingId === chatId || gen.stale)) openChat(chatId);
      showError(message);
    } else {
      if (restoreText && !state.drafts.get(chatId)) saveDraft(chatId, gen.userText);
      showError(titleOf(chatId) + ": " + message);
    }
    loadChats();
  }

  async function sendMessage() {
    const chatId = state.activeId;
    if (chatId === null || state.generations.has(chatId)) return;
    const content = el.input.value;
    if (!content.trim()) return;

    const gen = {
      userText: content,
      partial: "",
      streaming: false,
      controller: new AbortController(),
      bubble: null,
      userBubble: null,
      deleting: false,
      stale: false,
    };
    state.generations.set(chatId, gen);
    showError("");
    el.input.value = "";
    changeKeepingScroll(() => {
      gen.userBubble = appendBubble("user", content);
    });
    renderChatList();
    updateComposer();

    let res;
    try {
      res = await fetch("/api/chats/" + chatId + "/messages", {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "text/event-stream" },
        body: JSON.stringify({ content: content }),
        signal: gen.controller.signal,
      });
    } catch (err) {
      if (gen.controller.signal.aborted) return;
      failGeneration(chatId, gen, errorText(err, "Não foi possível enviar a mensagem."), true);
      return;
    }

    if (!res.ok) {
      const message = await readErrorMessage(res, sendFallback(res.status));
      if (gen.controller.signal.aborted) return;
      failGeneration(chatId, gen, message, true);
      return;
    }

    gen.streaming = true;
    if (chatId === state.activeId) {
      changeKeepingScroll(() => startStreamingBubble(gen));
    }

    try {
      await consumeStream(res, chatId, gen);
    } catch (err) {
      if (gen.controller.signal.aborted) return;
      failGeneration(chatId, gen, errorText(err, "Erro ao gerar a resposta."), false);
      return;
    }
    if (gen.controller.signal.aborted) return;

    finishGeneration(chatId, gen);
    // GET em voo ou resposta já vista pelo GET: recarrega a versão do servidor.
    if (chatId === state.activeId && (state.loadingId === chatId || gen.stale)) openChat(chatId);
    loadChats();
  }

  el.composer.addEventListener("submit", (event) => {
    event.preventDefault();
    sendMessage();
  });

  el.input.addEventListener("keydown", (event) => {
    if (event.key === "Enter" && !event.shiftKey && !event.isComposing && event.keyCode !== 229) {
      event.preventDefault();
      sendMessage();
    }
  });

  // ---------- início ----------

  updateComposer();
  loadChats();
})();
