(function () {
  'use strict';

  const MAX_CHARS = 4000;
  const DEFAULT_HINT = 'Enter envia. Shift+Enter quebra a linha.';
  const PENDING_TEXT = 'Gerando resposta…';
  const STREAM_INTERRUPTED = 'A conexão foi interrompida antes de terminar a resposta.';
  const JSON_HEADERS = { 'Content-Type': 'application/json' };
  const STATUS_MESSAGES = {
    404: 'Chat não encontrado.',
    409: 'Este chat já está gerando uma resposta. Aguarde terminar.',
    422: `A mensagem está vazia ou tem mais de ${MAX_CHARS} caracteres.`,
  };

  const els = {
    newChatForm: document.getElementById('new-chat-form'),
    newChatTitle: document.getElementById('new-chat-title'),
    listEmpty: document.getElementById('list-empty'),
    chatList: document.getElementById('chat-list'),
    chatTitle: document.getElementById('chat-title'),
    error: document.getElementById('error'),
    emptyState: document.getElementById('empty-state'),
    messages: document.getElementById('messages'),
    composer: document.getElementById('composer'),
    input: document.getElementById('message-input'),
    counter: document.getElementById('counter'),
    hint: document.getElementById('composer-hint'),
    sendBtn: document.getElementById('send-btn'),
  };

  let chats = [];
  let currentId = null;
  let viewSeq = 0; // descarta respostas de GET atrasadas
  const streams = new Map(); // id -> { userText, partial, controller, cancelled, ended, bubble }
  const drafts = new Map(); // id -> texto não enviado
  const pendingErrors = new Map(); // id -> erro de geração ocorrido com o chat fora da tela

  // ---------- utilitários ----------

  function countChars(text) {
    return [...text].length; // o backend conta code points
  }

  function userError(message) {
    const err = new Error(message);
    err.userMessage = message;
    return err;
  }

  function describeError(err) {
    return err && err.userMessage ? err.userMessage : 'Falha de conexão com o servidor. Tente novamente.';
  }

  function httpErrorMessage(res) {
    return STATUS_MESSAGES[res.status] || `Erro do servidor (HTTP ${res.status}).`;
  }

  function showError(message) {
    els.error.textContent = message;
    els.error.hidden = false;
  }

  function hideError() {
    els.error.textContent = '';
    els.error.hidden = true;
  }

  function isNearBottom() {
    const m = els.messages;
    return m.scrollHeight - m.scrollTop - m.clientHeight < 48;
  }

  function scrollToBottom() {
    els.messages.scrollTop = els.messages.scrollHeight;
  }

  // ---------- renderização ----------

  function renderChatList() {
    els.chatList.textContent = '';
    els.listEmpty.hidden = chats.length > 0;

    for (const chat of chats) {
      const li = document.createElement('li');
      li.className = 'chat-item';

      const openBtn = document.createElement('button');
      openBtn.type = 'button';
      openBtn.className = 'chat-open';
      openBtn.textContent = chat.title;
      if (chat.id === currentId) {
        openBtn.setAttribute('aria-current', 'true');
      }
      if (streams.has(chat.id)) {
        const badge = document.createElement('span');
        badge.className = 'badge';
        badge.textContent = 'gerando…';
        openBtn.appendChild(badge);
      }
      openBtn.addEventListener('click', () => openChat(chat.id));

      const delBtn = document.createElement('button');
      delBtn.type = 'button';
      delBtn.className = 'chat-delete';
      delBtn.textContent = 'Apagar';
      delBtn.setAttribute('aria-label', `Apagar chat ${chat.title}`);
      delBtn.addEventListener('click', () => deleteChat(chat.id, chat.title));

      li.append(openBtn, delBtn);
      els.chatList.appendChild(li);
    }
  }

  function appendMessage(role, text, pending) {
    const item = document.createElement('div');
    item.className = `message message-${role}`;

    const author = document.createElement('span');
    author.className = 'message-author';
    author.textContent = role === 'user' ? 'Você' : 'Assistente';

    const bubble = document.createElement('div');
    bubble.className = pending ? 'bubble pending' : 'bubble';
    bubble.textContent = text || (pending ? PENDING_TEXT : '');

    item.append(author, bubble);
    els.messages.appendChild(item);
    return bubble;
  }

  function updateEmptyState() {
    const noChat = currentId === null;
    const empty = noChat || els.messages.childElementCount === 0;
    els.emptyState.hidden = !empty;
    els.messages.hidden = empty;
    if (noChat) {
      els.emptyState.textContent = 'Nenhum chat aberto. Crie um na barra lateral ou escolha um da lista.';
    } else {
      els.emptyState.textContent = 'Esta conversa ainda não tem mensagens. Escreva abaixo para começar.';
    }
  }

  function updateComposer() {
    const text = els.input.value;
    const len = countChars(text);
    const over = len > MAX_CHARS;
    const busy = currentId !== null && streams.has(currentId);

    els.input.disabled = currentId === null;
    els.counter.textContent = `${len} / ${MAX_CHARS}`;
    els.counter.classList.toggle('over-limit', over);
    els.sendBtn.disabled = currentId === null || busy || over || text.trim() === '';

    if (busy) {
      els.hint.textContent = 'Este chat está gerando uma resposta. Aguarde para enviar outra mensagem.';
      els.hint.classList.remove('warning');
    } else if (over) {
      els.hint.textContent = `A mensagem passou do limite de ${MAX_CHARS} caracteres.`;
      els.hint.classList.add('warning');
    } else {
      els.hint.textContent = DEFAULT_HINT;
      els.hint.classList.remove('warning');
    }
  }

  function renderChat(chat) {
    const st = streams.get(chat.id);
    els.chatTitle.textContent = chat.title;
    els.messages.textContent = '';

    for (const m of chat.messages || []) {
      appendMessage(m.role, m.content, false);
    }

    if (st) {
      // A mensagem do usuário já pode estar salva pelo backend; só recria se faltar.
      const msgs = chat.messages || [];
      const last = msgs[msgs.length - 1];
      if (!(last && last.role === 'user' && last.content === st.userText)) {
        appendMessage('user', st.userText, false);
      }
      st.bubble = appendMessage('assistant', st.partial, true);
    }

    updateEmptyState();
    updateComposer();
    scrollToBottom();
  }

  // ---------- dados ----------

  async function loadChats() {
    try {
      const res = await fetch('/api/chats');
      if (!res.ok) throw userError(httpErrorMessage(res));
      chats = await res.json();
      renderChatList();
    } catch (err) {
      showError('Não foi possível carregar a lista de chats.');
    }
  }

  async function loadMessages(id) {
    const seq = ++viewSeq;
    let chat;
    try {
      const res = await fetch(`/api/chats/${id}`);
      if (!res.ok) {
        throw userError(res.status === 404 ? 'Este chat não existe mais.' : httpErrorMessage(res));
      }
      chat = await res.json();
    } catch (err) {
      if (seq === viewSeq && currentId === id) showError(describeError(err));
      return;
    }
    if (seq !== viewSeq || currentId !== id) return; // o usuário já abriu outro chat
    renderChat(chat);
  }

  async function openChat(id) {
    if (currentId !== id) {
      if (currentId !== null) {
        if (els.input.value) drafts.set(currentId, els.input.value);
        else drafts.delete(currentId);
      }
      currentId = id;
      els.input.value = drafts.get(id) || '';
      drafts.delete(id);
      const info = chats.find((c) => c.id === id);
      els.chatTitle.textContent = info ? info.title : '';
      els.messages.textContent = ''; // não mostra mensagens do chat anterior durante o GET
      hideError();
      const pending = pendingErrors.get(id);
      if (pending) {
        pendingErrors.delete(id);
        showError(pending);
      }
    }
    renderChatList();
    updateComposer();
    await loadMessages(id);
  }

  async function deleteChat(id, title) {
    if (!window.confirm(`Apagar o chat "${title}"? Esta ação não pode ser desfeita.`)) return;
    hideError();

    // Antes do DELETE: o servidor pode encerrar o stream com evento error
    const st = streams.get(id);
    if (st) st.cancelled = true;
    if (currentId === id) viewSeq++; // descarta GET em andamento do chat apagado

    try {
      const res = await fetch(`/api/chats/${id}`, { method: 'DELETE' });
      if (res.status !== 204 && !res.ok) throw userError(httpErrorMessage(res));
    } catch (err) {
      // O chat continua existindo
      const current = streams.get(id);
      if (current) {
        if (current.ended) streams.delete(id); // o stream já encerrou durante a espera
        else current.cancelled = false; // o stream continua vivo
      }
      showError(describeError(err));
      if (currentId === id) loadMessages(id); // recarrega, pois o GET anterior foi descartado
      renderChatList();
      updateComposer();
      await loadChats();
      return;
    }

    const live = streams.get(id);
    if (live) {
      live.cancelled = true; // o stream cancelado não deve mostrar erro
      live.controller.abort();
      streams.delete(id);
    }
    drafts.delete(id);
    pendingErrors.delete(id);

    if (currentId === id) {
      currentId = null;
      viewSeq++; // descarta GETs em andamento
      els.input.value = '';
      els.chatTitle.textContent = 'Selecione um chat';
      els.messages.textContent = '';
      els.chatTitle.focus();
    }

    await loadChats();
    updateEmptyState();
    updateComposer();
  }

  // ---------- envio e streaming ----------

  function failBeforeStream(id, st, text, message) {
    if (st.cancelled) {
      st.ended = true;
      return;
    }
    streams.delete(id);

    if (currentId === id) {
      els.input.value = text; // devolve o texto ao compositor
      showError(message);
      loadMessages(id); // remove a mensagem otimista
    } else {
      drafts.set(id, text);
      pendingErrors.set(id, message);
    }
    renderChatList();
    updateComposer();
  }

  function finishWithError(id, message) {
    streams.delete(id);

    if (currentId === id) {
      showError(message);
      loadMessages(id); // remove a resposta parcial, mantém a mensagem do usuário
    } else {
      pendingErrors.set(id, message);
    }
    renderChatList();
    updateComposer();
  }

  async function finishDone(id) {
    streams.delete(id);
    updateComposer();
    await loadChats(); // a ordem dos chats muda
    if (currentId === id) await loadMessages(id);
  }

  // Trata um evento SSE já extraído. Retorna { done } ou { error } quando terminal.
  function handleEvent(id, st, raw) {
    const dataLines = raw
      .split('\n')
      .filter((line) => line.startsWith('data:'))
      .map((line) => line.slice(5).replace(/^ /, ''));
    if (dataLines.length === 0) return null;

    let payload;
    try {
      payload = JSON.parse(dataLines.join('\n'));
    } catch (err) {
      return null;
    }

    if (payload.error !== undefined) {
      return { error: `Não foi possível gerar a resposta: ${payload.error}` };
    }
    if (typeof payload.delta === 'string') {
      st.partial += payload.delta;
      if (currentId === id && st.bubble) {
        const near = isNearBottom();
        st.bubble.textContent = st.partial || PENDING_TEXT;
        if (near) scrollToBottom();
      }
      return null;
    }
    if (payload.done) {
      return { done: true };
    }
    return null;
  }

  async function readStream(id, st, res) {
    const reader = res.body.getReader();
    const decoder = new TextDecoder();
    let buffer = '';
    let result = null;

    try {
      while (!result) {
        const { value, done } = await reader.read();
        if (done) break;
        buffer = (buffer + decoder.decode(value, { stream: true })).replace(/\r\n/g, '\n');

        let end;
        while (!result && (end = buffer.indexOf('\n\n')) !== -1) {
          const raw = buffer.slice(0, end);
          buffer = buffer.slice(end + 2);
          result = handleEvent(id, st, raw);
        }
      }
    } catch (err) {
      if (st.cancelled) { // chat apagado: encerramento silencioso
        st.ended = true;
        return;
      }
      result = { error: STREAM_INTERRUPTED };
    }

    if (st.cancelled) {
      st.ended = true;
      return;
    }
    if (!result) result = { error: STREAM_INTERRUPTED }; // terminou sem done nem error

    if (result.error !== undefined) {
      reader.cancel().catch(() => {});
      finishWithError(id, result.error);
    } else {
      await finishDone(id);
    }
  }

  async function sendMessage() {
    const id = currentId;
    if (id === null || streams.has(id)) return;

    hideError();
    const text = els.input.value;
    if (!text.trim()) {
      showError('Digite uma mensagem antes de enviar.');
      return;
    }
    if (countChars(text) > MAX_CHARS) {
      showError(`A mensagem tem mais de ${MAX_CHARS} caracteres.`);
      return;
    }

    const st = {
      userText: text,
      partial: '',
      controller: new AbortController(),
      cancelled: false,
      ended: false,
      bubble: null,
    };
    streams.set(id, st);

    // Mensagem otimista, sem esperar o servidor
    els.input.value = '';
    appendMessage('user', text, false);
    st.bubble = appendMessage('assistant', '', true);
    updateEmptyState();
    updateComposer();
    renderChatList();
    scrollToBottom();

    let res;
    try {
      res = await fetch(`/api/chats/${id}/messages`, {
        method: 'POST',
        headers: JSON_HEADERS,
        body: JSON.stringify({ content: text }),
        signal: st.controller.signal,
      });
    } catch (err) {
      failBeforeStream(id, st, text, 'Falha de conexão ao enviar a mensagem. Verifique a rede e tente novamente.');
      return;
    }

    if (!res.ok) {
      failBeforeStream(id, st, text, httpErrorMessage(res));
      return;
    }
    if (!res.body) {
      failBeforeStream(id, st, text, 'Resposta inesperada do servidor.');
      return;
    }

    await readStream(id, st, res);
  }

  // ---------- eventos ----------

  els.newChatForm.addEventListener('submit', async (event) => {
    event.preventDefault();
    hideError();
    const title = els.newChatTitle.value.trim();
    if (!title) {
      showError('Informe um título para o novo chat.');
      els.newChatTitle.focus();
      return;
    }

    try {
      const res = await fetch('/api/chats', {
        method: 'POST',
        headers: JSON_HEADERS,
        body: JSON.stringify({ title }),
      });
      if (!res.ok) throw userError(httpErrorMessage(res));
      const chat = await res.json();
      els.newChatTitle.value = '';
      chats = [chat, ...chats];
      await openChat(chat.id);
    } catch (err) {
      showError(describeError(err));
    }
  });

  els.composer.addEventListener('submit', (event) => {
    event.preventDefault();
    sendMessage();
  });

  els.input.addEventListener('keydown', (event) => {
    // Não envia durante composição de IME
    if (event.isComposing || event.keyCode === 229) return;
    if (event.key === 'Enter' && !event.shiftKey) {
      event.preventDefault();
      sendMessage();
    }
  });

  els.input.addEventListener('input', updateComposer);

  // ---------- início ----------

  updateEmptyState();
  updateComposer();
  loadChats();
})();
