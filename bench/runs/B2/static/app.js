(() => {
  'use strict';

  const el = {
    newForm: document.getElementById('new-chat-form'),
    newTitle: document.getElementById('new-chat-title'),
    listStatus: document.getElementById('list-status'),
    list: document.getElementById('chat-list'),
    empty: document.getElementById('empty-state'),
    view: document.getElementById('chat-view'),
    title: document.getElementById('chat-title'),
    status: document.getElementById('status'),
    messages: document.getElementById('messages'),
    form: document.getElementById('message-form'),
    input: document.getElementById('message-input'),
    send: document.getElementById('send-btn'),
  };

  const ERRORS = {
    404: 'Chat não encontrado.',
    409: 'Este chat ainda está gerando uma resposta.',
    422: 'Mensagem inválida: vazia ou com mais de 4000 caracteres.',
  };
  const JSON_HEADERS = { 'Content-Type': 'application/json' };

  let chats = [];
  let currentId = null;
  let listSeq = 0;
  let loadSeq = 0;
  // id -> { userText, text, controller, textNode, userEl, partialEl }
  const gens = new Map();
  // id -> mensagem de erro da última geração que falhou
  const errors = new Map();

  const h = (tag, cls, text) => {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text !== undefined) node.textContent = text;
    return node;
  };

  function setStatus(msg, isError = false) {
    el.status.textContent = msg;
    el.status.classList.toggle('error', isError);
  }

  function setListStatus(msg, isError = false) {
    el.listStatus.textContent = msg;
    el.listStatus.classList.toggle('error', isError);
  }

  // Rola para o fim só se o usuário já estava no fim (ou se forçado).
  function stick(fn, force = false) {
    const m = el.messages;
    const atEnd = force || m.scrollHeight - m.scrollTop - m.clientHeight < 40;
    fn();
    if (atEnd) m.scrollTop = m.scrollHeight;
  }

  function bubble(role, content) {
    const node = h('div', `msg ${role}`);
    const body = h('div', 'text');
    body.append(content);
    node.append(h('span', 'who', role === 'user' ? 'Você' : 'Assistente'), body);
    return node;
  }

  // Nós de uma geração em andamento: bolha do usuário (se o servidor ainda não a tem) + parcial.
  function genNodes(g, last) {
    const nodes = [];
    if (!(last && last.role === 'user' && last.content === g.userText)) {
      g.userEl = bubble('user', g.userText);
      nodes.push(g.userEl);
    }
    g.textNode = document.createTextNode(g.text);
    g.partialEl = bubble('assistant', g.textNode);
    nodes.push(g.partialEl);
    return nodes;
  }

  function renderMessages(msgs, keepScroll = false) {
    const m = el.messages;
    const prevTop = m.scrollTop;
    const wasAtEnd = m.scrollHeight - m.scrollTop - m.clientHeight < 40;
    const g = gens.get(currentId);
    const nodes = msgs.map((x) => bubble(x.role, x.content));
    if (g) nodes.push(...genNodes(g, msgs[msgs.length - 1]));
    if (!nodes.length) nodes.push(h('p', 'muted', 'Nenhuma mensagem ainda.'));
    m.replaceChildren(...nodes);
    m.scrollTop = !keepScroll || wasAtEnd ? m.scrollHeight : prevTop;
  }

  function updateComposer() {
    const busy = currentId !== null && gens.has(currentId);
    el.send.disabled = busy;
    el.send.textContent = busy ? 'Gerando…' : 'Enviar';
  }

  function renderList() {
    el.list.replaceChildren();
    if (!chats.length) {
      el.list.append(h('li', 'muted', 'Nenhum chat ainda'));
      return;
    }
    for (const c of chats) {
      const open = h('button', 'chat-open', c.title);
      open.type = 'button';
      if (c.id === currentId) open.setAttribute('aria-current', 'true');
      open.addEventListener('click', () => openChat(c.id));

      const del = h('button', 'chat-del', 'Apagar');
      del.type = 'button';
      del.setAttribute('aria-label', `Apagar chat ${c.title}`);
      del.addEventListener('click', () => deleteChat(c.id, c.title));

      const li = h('li', 'chat-item');
      li.append(open, del);
      el.list.append(li);
    }
  }

  async function loadChats() {
    const seq = ++listSeq;
    try {
      const res = await fetch('/api/chats');
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (seq !== listSeq) return;
      chats = data;
      setListStatus('');
      renderList();
    } catch {
      setListStatus('Não foi possível carregar a lista de chats.', true);
    }
  }

  function showEmpty() {
    currentId = null;
    el.view.hidden = true;
    el.empty.hidden = false;
    el.messages.replaceChildren();
    el.title.textContent = '';
    setStatus('');
    renderList();
    updateComposer();
  }

  function openChat(id) {
    currentId = id;
    const c = chats.find((x) => x.id === id);
    el.title.textContent = c ? c.title : '';
    el.empty.hidden = true;
    el.view.hidden = false;
    el.messages.replaceChildren();
    setStatus('Carregando…');
    const g = gens.get(id);
    if (g) el.messages.append(...genNodes(g, null));
    renderList();
    updateComposer();
    loadChat(id);
  }

  async function loadChat(id, keepScroll = false) {
    const seq = ++loadSeq;
    const stale = () => seq !== loadSeq || currentId !== id;
    try {
      const res = await fetch(`/api/chats/${id}`);
      if (stale()) return; // resposta atrasada de outra carga ou de outro chat
      if (res.status === 404) {
        showEmpty();
        setListStatus('Chat não encontrado.', true);
        loadChats();
        return;
      }
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const chat = await res.json();
      if (stale()) return;
      el.title.textContent = chat.title;
      renderMessages(chat.messages, keepScroll);
      const err = errors.get(id);
      if (err) setStatus(err, true);
      else setStatus('');
    } catch {
      if (!stale()) setStatus('Não foi possível abrir o chat.', true);
    }
  }

  async function createChat(event) {
    event.preventDefault();
    const title = el.newTitle.value.trim();
    if (!title) {
      setListStatus('Informe um título para o chat.', true);
      return;
    }
    try {
      const res = await fetch('/api/chats', {
        method: 'POST',
        headers: JSON_HEADERS,
        body: JSON.stringify({ title }),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const chat = await res.json();
      el.newTitle.value = '';
      await loadChats();
      openChat(chat.id);
    } catch {
      setListStatus('Não foi possível criar o chat.', true);
    }
  }

  async function deleteChat(id, title) {
    if (!confirm(`Apagar o chat "${title}"? Esta ação não pode ser desfeita.`)) return;
    const g = gens.get(id);
    if (g) {
      gens.delete(id);
      g.controller.abort();
    }
    updateComposer();
    try {
      const res = await fetch(`/api/chats/${id}`, { method: 'DELETE' });
      if (!res.ok && res.status !== 404) throw new Error(`HTTP ${res.status}`);
    } catch {
      setListStatus('Não foi possível apagar o chat.', true);
      return;
    }
    errors.delete(id);
    if (currentId === id) showEmpty();
    await loadChats();
  }

  // Encerra a geração de (id, g) se ela ainda é a ativa. Retorna false se já foi descartada.
  function end(id, g) {
    if (gens.get(id) !== g) return false;
    gens.delete(id);
    updateComposer();
    loadChats();
    return true;
  }

  function complete(id, g) {
    if (!end(id, g)) return;
    if (currentId === id) loadChat(id, true);
  }

  function fail(id, g, msg) {
    errors.set(id, msg);
    if (!end(id, g)) return;
    if (currentId === id) {
      g.partialEl?.remove();
      setStatus(msg, true);
    }
  }

  function reject(id, g, code) {
    const msg = ERRORS[code] || `Erro ao enviar (HTTP ${code}).`;
    errors.set(id, msg);
    if (!end(id, g)) return;
    if (currentId !== id) return;
    g.userEl?.remove();
    g.partialEl?.remove();
    if (!el.input.value) el.input.value = g.userText;
    setStatus(msg, true);
  }

  function appendDelta(id, g, delta) {
    if (gens.get(id) !== g) return;
    g.text += delta;
    if (currentId === id && g.textNode) {
      stick(() => g.textNode.appendData(delta));
    }
  }

  // Um evento SSE é o bloco entre linhas em branco; lê as linhas "data:".
  function parseEvent(block) {
    const data = block
      .split(/\r?\n/)
      .filter((line) => line.startsWith('data:'))
      .map((line) => line.slice(5).replace(/^ /, ''))
      .join('\n');
    return data ? JSON.parse(data) : null;
  }

  async function readStream(res, id, g) {
    const reader = res.body.getReader();
    const decoder = new TextDecoder();
    let buf = '';
    try {
      for (;;) {
        const { value, done } = await reader.read();
        buf += done ? decoder.decode() + '\n\n' : decoder.decode(value, { stream: true });
        let sep;
        while ((sep = /\r?\n\r?\n/.exec(buf))) {
          const ev = parseEvent(buf.slice(0, sep.index));
          buf = buf.slice(sep.index + sep[0].length);
          if (!ev || typeof ev !== 'object') continue;
          if ('error' in ev) return fail(id, g, `Erro: ${ev.error}`);
          if (ev.done) return complete(id, g);
          if (typeof ev.delta === 'string') appendDelta(id, g, ev.delta);
        }
        if (done) return fail(id, g, 'A conexão caiu antes do fim da resposta.');
      }
    } finally {
      reader.cancel().catch(() => {});
    }
  }

  async function send(event) {
    event.preventDefault();
    const id = currentId;
    const text = el.input.value.trim();
    if (id === null || !text || gens.has(id)) return;

    const g = {
      userText: text,
      text: '',
      controller: new AbortController(),
      textNode: null,
      userEl: null,
      partialEl: null,
    };
    gens.set(id, g);
    errors.delete(id);
    el.input.value = '';
    updateComposer();

    if (currentId === id) {
      setStatus('');
      el.messages.querySelector('.muted')?.remove();
      stick(() => el.messages.append(...genNodes(g, null)), true);
    }

    try {
      const res = await fetch(`/api/chats/${id}/messages`, {
        method: 'POST',
        headers: JSON_HEADERS,
        body: JSON.stringify({ content: text }),
        signal: g.controller.signal,
      });
      if (!res.ok) return reject(id, g, res.status);
      await readStream(res, id, g);
    } catch {
      fail(id, g, 'Falha de conexão com o servidor.');
    }
  }

  el.newForm.addEventListener('submit', createChat);
  el.form.addEventListener('submit', send);
  el.input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) {
      e.preventDefault();
      el.form.requestSubmit();
    }
  });

  loadChats();
})();
