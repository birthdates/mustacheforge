# frozen_string_literal: true

require 'webrick'
require 'json'
require 'mustache'

class Mustache
  # Zero-dependency interactive Web Studio powered by WEBrick.
  class Studio
    def initialize(host: '127.0.0.1', port: 4567, store: Store.new)
      @host = host
      @port = port
      @store = store
    end

    def start
      server = WEBrick::HTTPServer.new(
        BindAddress: @host,
        Port: @port,
        Logger: WEBrick::Log.new($stderr, WEBrick::Log::WARN),
        AccessLog: []
      )

      mount_routes(server)
      trap('INT') { server.shutdown }
      trap('TERM') { server.shutdown }

      puts "MustacheForge Studio running at http://#{@host}:#{@port}"
      puts 'Press Ctrl+C to stop.'
      server.start
    end

    private

    def mount_routes(server)
      server.mount_proc('/') do |req, res|
        res.status = 200
        res['Content-Type'] = 'text/html; charset=utf-8'
        res.body = studio_html
      end

      server.mount_proc('/api/render') do |req, res|
        handle_json(res) do
          body = parse_json_body(req)
          tpl = body['template'].to_s
          raw_ctx = body['context'].to_s
          use_helpers = body.fetch('helpers', true)

          ctx = raw_ctx.strip.empty? ? {} : JSON.parse(raw_ctx)
          raise ArgumentError, 'Context JSON must be an object ({ ... })' unless ctx.is_a?(Hash)

          validation = Analyzer.validate(tpl)
          analysis = Analyzer.analyze(tpl)
          missing = Analyzer.missing_keys(tpl, ctx)
          effective_ctx = use_helpers ? Helpers.merge_into(ctx) : ctx
          output = Mustache.render(tpl, effective_ctx)

          {
            output: output,
            validation: validation,
            analysis: {
              variables: analysis[:variables],
              sections: analysis[:sections],
              inverted_sections: analysis[:inverted_sections],
              partials: analysis[:partials],
              comments: analysis[:comments],
              tags: analysis[:tags],
              max_depth: analysis[:max_depth]
            },
            missing_keys: missing,
            helpers: Helpers.names
          }
        end
      end

      server.mount_proc('/api/snippets') do |req, res|
        handle_json(res) do
          case req.request_method
          when 'GET'
            { snippets: @store.all }
          when 'POST'
            body = parse_json_body(req)
            { snippet: @store.save(body), snippets: @store.all }
          when 'DELETE'
            id = req.query['id']
            raise ArgumentError, 'Missing snippet id' if id.nil? || id.empty?
            @store.delete(id)
            { snippets: @store.all }
          else
            res.status = 405
            { error: "Method #{req.request_method} not allowed" }
          end
        end
      end

      server.mount_proc('/api/helpers') do |_req, res|
        handle_json(res) do
          { helpers: Helpers.names }
        end
      end
    end

    def parse_json_body(req)
      raw = req.body.to_s
      return {} if raw.strip.empty?
      JSON.parse(raw)
    end

    def handle_json(res)
      res['Content-Type'] = 'application/json; charset=utf-8'
      data = yield
      res.status = 200 if res.status.nil? || res.status == 0
      res.body = JSON.generate(data)
    rescue JSON::ParserError => e
      res.status = 400
      res.body = JSON.generate({ error: "Invalid JSON: #{e.message}" })
    rescue StandardError => e
      res.status = 422
      res.body = JSON.generate({ error: e.message })
    end

    def studio_html
      <<~HTML
        <!DOCTYPE html>
        <html lang="en" data-theme="dark">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>MustacheForge Studio</title>
          <style>
            :root[data-theme="dark"] {
              --bg: #0b1020; --panel: #121a30; --panel-2: #17213d;
              --border: #263253; --text: #e2e8f0; --muted: #94a3b8;
              --accent: #6366f1; --accent-hover: #818cf8;
              --ok: #22c55e; --warn: #f59e0b; --err: #ef4444;
            }
            :root[data-theme="light"] {
              --bg: #f1f5f9; --panel: #ffffff; --panel-2: #f8fafc;
              --border: #cbd5e1; --text: #0f172a; --muted: #475569;
              --accent: #4f46e5; --accent-hover: #4338ca;
              --ok: #16a34a; --warn: #d97706; --err: #dc2626;
            }
            * { box-sizing: border-box; }
            body {
              margin: 0; font-family: system-ui, -apple-system, sans-serif;
              background: var(--bg); color: var(--text); height: 100vh;
              display: flex; flex-direction: column; overflow: hidden;
            }
            header {
              display: flex; align-items: center; justify-content: space-between;
              padding: 10px 16px; background: var(--panel); border-bottom: 1px solid var(--border);
              gap: 12px;
            }
            .brand { display: flex; align-items: center; gap: 10px; font-weight: 700; font-size: 15px; }
            .badge {
              font-size: 11px; padding: 2px 8px; border-radius: 999px;
              background: var(--panel-2); color: var(--accent-hover); border: 1px solid var(--border);
            }
            .toolbar { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
            button, select, input {
              background: var(--panel-2); color: var(--text); border: 1px solid var(--border);
              border-radius: 6px; padding: 6px 10px; font-size: 13px; cursor: pointer;
            }
            button:hover { border-color: var(--accent); }
            button.primary { background: var(--accent); border-color: var(--accent); color: #fff; font-weight: 600; }
            button.primary:hover { background: var(--accent-hover); }
            main {
              flex: 1; display: grid; grid-template-columns: 1fr 1fr; gap: 1px;
              background: var(--border); min-height: 0;
            }
            .pane { display: flex; flex-direction: column; background: var(--panel); min-height: 0; }
            .editors { display: grid; grid-template-rows: 1.2fr 1fr; gap: 1px; background: var(--border); min-height: 0; }
            .pane-head {
              display: flex; align-items: center; justify-content: space-between;
              padding: 8px 12px; font-size: 12px; font-weight: 600; color: var(--muted);
              background: var(--panel-2); border-bottom: 1px solid var(--border);
              text-transform: uppercase; letter-spacing: 0.04em;
            }
            textarea {
              flex: 1; width: 100%; border: 0; outline: none; resize: none;
              padding: 12px; background: var(--panel); color: var(--text);
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 13px; line-height: 1.5;
            }
            .tabs { display: flex; gap: 4px; }
            .tab { padding: 4px 10px; font-size: 12px; border-radius: 5px; border: 1px solid transparent; }
            .tab.active { background: var(--panel); border-color: var(--border); color: var(--text); }
            .preview-wrap { flex: 1; overflow: auto; padding: 14px; background: #fff; color: #0f172a; }
            .preview-wrap.raw {
              background: var(--panel); color: var(--text);
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace; white-space: pre-wrap; font-size: 13px;
            }
            .status {
              padding: 6px 14px; font-size: 12px; display: flex; align-items: center; justify-content: space-between;
              background: var(--panel-2); border-top: 1px solid var(--border); color: var(--muted);
            }
            .status .ok { color: var(--ok); }
            .status .warn { color: var(--warn); }
            .status .err { color: var(--err); }
            .chip {
              display: inline-block; padding: 3px 8px; margin: 3px; border-radius: 999px;
              background: var(--panel-2); border: 1px solid var(--border); font-size: 12px;
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
            }
            .modal-backdrop {
              position: fixed; inset: 0; background: rgba(0,0,0,0.6); display: none;
              align-items: center; justify-content: center; z-index: 50;
            }
            .modal-backdrop.open { display: flex; }
            .modal {
              width: min(460px, 92vw); background: var(--panel); border: 1px solid var(--border);
              border-radius: 10px; padding: 18px;
            }
            .modal h3 { margin: 0 0 12px; }
            .shortcut { display: flex; justify-content: space-between; padding: 6px 0; border-bottom: 1px solid var(--border); font-size: 13px; }
            kbd {
              background: var(--panel-2); border: 1px solid var(--border); border-radius: 4px;
              padding: 1px 6px; font-size: 12px; font-family: ui-monospace, monospace;
            }
          </style>
        </head>
        <body>
          <header>
            <div class="brand">
              <span>&#123;&#123;MustacheForge&#125;&#125;</span>
              <span class="badge">v#{Mustache::VERSION}</span>
            </div>
            <div class="toolbar">
              <select id="snippetSelect" title="Load snippet"></select>
              <button id="saveBtn">Save</button>
              <button id="deleteBtn">Delete</button>
              <button id="copyBtn">Copy Output</button>
              <button id="themeBtn" title="Toggle theme">Theme</button>
              <button id="helpBtn" title="Keyboard shortcuts">?</button>
              <button class="primary" id="renderBtn">Render</button>
            </div>
          </header>

          <main>
            <div class="editors">
              <div class="pane">
                <div class="pane-head">
                  <span>Template (Mustache)</span>
                  <label style="text-transform:none;font-weight:400;display:flex;align-items:center;gap:6px;">
                    <input type="checkbox" id="helpersToggle" checked /> Helpers
                  </label>
                </div>
                <textarea id="templateInput" spellcheck="false"></textarea>
              </div>
              <div class="pane">
                <div class="pane-head">
                  <span>Context (JSON)</span>
                  <button id="formatJsonBtn" style="padding:2px 8px;font-size:11px;">Format</button>
                </div>
                <textarea id="contextInput" spellcheck="false"></textarea>
              </div>
            </div>

            <div class="pane">
              <div class="pane-head">
                <div class="tabs">
                  <button class="tab active" data-tab="html">Preview</button>
                  <button class="tab" data-tab="raw">Raw</button>
                  <button class="tab" data-tab="inspect">Inspect</button>
                  <button class="tab" data-tab="helpers">Helpers</button>
                </div>
                <span id="metaStats"></span>
              </div>
              <div id="previewPane" class="preview-wrap"></div>
            </div>
          </main>

          <div class="status">
            <span id="statusText" class="ok">Ready</span>
            <span>Press <kbd>?</kbd> for shortcuts &middot; <kbd>Ctrl/Cmd+Enter</kbd> to render</span>
          </div>

          <div class="modal-backdrop" id="helpModal">
            <div class="modal">
              <h3>Keyboard Shortcuts</h3>
              <div class="shortcut"><span>Render template</span><kbd>Ctrl / Cmd + Enter</kbd></div>
              <div class="shortcut"><span>Toggle shortcut help</span><kbd>?</kbd></div>
              <div class="shortcut"><span>Save snippet</span><kbd>Ctrl / Cmd + S</kbd></div>
              <div class="shortcut"><span>Close modal</span><kbd>Esc</kbd></div>
              <div style="margin-top:14px;text-align:right;">
                <button id="closeHelpBtn">Close</button>
              </div>
            </div>
          </div>

          <script>
            const el = (id) => document.getElementById(id);
            let snippets = [];
            let lastResult = null;
            let activeTab = 'html';
            let timer = null;

            async function loadSnippets() {
              const res = await fetch('/api/snippets');
              const data = await res.json();
              snippets = data.snippets || [];
              const sel = el('snippetSelect');
              sel.innerHTML = '';
              snippets.forEach((s) => {
                const opt = document.createElement('option');
                opt.value = s.id;
                opt.textContent = s.name;
                sel.appendChild(opt);
              });
              if (snippets.length && !el('templateInput').value) {
                applySnippet(snippets[0]);
              }
            }

            function applySnippet(s) {
              if (!s) return;
              el('snippetSelect').value = s.id;
              el('templateInput').value = s.template || '';
              el('contextInput').value = s.context || '{}';
              renderNow();
            }

            async function renderNow() {
              const status = el('statusText');
              try {
                const res = await fetch('/api/render', {
                  method: 'POST',
                  headers: { 'Content-Type': 'application/json' },
                  body: JSON.stringify({
                    template: el('templateInput').value,
                    context: el('contextInput').value,
                    helpers: el('helpersToggle').checked
                  })
                });
                const data = await res.json();
                if (!res.ok) {
                  status.className = 'err';
                  status.textContent = data.error || 'Render error';
                  return;
                }
                lastResult = data;
                renderActiveTab();
                const errs = (data.validation && data.validation.errors) || [];
                const missing = data.missing_keys || [];
                if (errs.length) {
                  status.className = 'err';
                  status.textContent = `Line ${errs[0].line}: ${errs[0].message}`;
                } else if (missing.length) {
                  status.className = 'warn';
                  status.textContent = `Missing keys: ${missing.join(', ')}`;
                } else {
                  status.className = 'ok';
                  status.textContent = `Valid template • ${data.analysis.tags} tags • depth ${data.analysis.max_depth}`;
                }
                el('metaStats').textContent = `${data.analysis.variables.length} vars · ${data.analysis.sections.length} sections`;
              } catch (e) {
                status.className = 'err';
                status.textContent = e.message;
              }
            }

            function renderActiveTab() {
              const pane = el('previewPane');
              if (!lastResult) return;
              if (activeTab === 'html') {
                pane.className = 'preview-wrap';
                pane.innerHTML = lastResult.output;
              } else if (activeTab === 'raw') {
                pane.className = 'preview-wrap raw';
                pane.textContent = lastResult.output;
              } else if (activeTab === 'inspect') {
                pane.className = 'preview-wrap raw';
                const a = lastResult.analysis;
                pane.innerHTML = [
                  '<div><strong>Variables:</strong> ' + (a.variables.map(v => `<span class="chip">${v}</span>`).join('') || 'none') + '</div>',
                  '<div style="margin-top:10px"><strong>Sections:</strong> ' + (a.sections.map(v => `<span class="chip">#${v}</span>`).join('') || 'none') + '</div>',
                  '<div style="margin-top:10px"><strong>Inverted:</strong> ' + (a.inverted_sections.map(v => `<span class="chip">^${v}</span>`).join('') || 'none') + '</div>',
                  '<div style="margin-top:10px"><strong>Partials:</strong> ' + (a.partials.map(v => `<span class="chip">&gt;${v}</span>`).join('') || 'none') + '</div>',
                  '<div style="margin-top:10px"><strong>Missing Keys:</strong> ' + (lastResult.missing_keys.map(v => `<span class="chip" style="border-color:var(--warn)">${v}</span>`).join('') || 'none') + '</div>',
                  '<div style="margin-top:10px"><strong>Diagnostics:</strong> ' + JSON.stringify(lastResult.validation, null, 2) + '</div>'
                ].join('');
              } else if (activeTab === 'helpers') {
                pane.className = 'preview-wrap raw';
                pane.innerHTML = '<div style="margin-bottom:8px"><strong>Built-in Helpers</strong> (wrap any text as a section):</div>' +
                  lastResult.helpers.map(h => `<div style="margin:6px 0"><span class="chip">{{#${h}}}...{{/${h}}}</span></div>`).join('');
              }
            }

            el('snippetSelect').addEventListener('change', (e) => {
              applySnippet(snippets.find(s => s.id === e.target.value));
            });
            el('templateInput').addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(renderNow, 180); });
            el('contextInput').addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(renderNow, 180); });
            el('helpersToggle').addEventListener('change', renderNow);
            el('renderBtn').addEventListener('click', renderNow);
            el('formatJsonBtn').addEventListener('click', () => {
              try {
                el('contextInput').value = JSON.stringify(JSON.parse(el('contextInput').value), null, 2);
                renderNow();
              } catch (e) {
                el('statusText').className = 'err';
                el('statusText').textContent = 'Invalid JSON: ' + e.message;
              }
            });
            el('copyBtn').addEventListener('click', async () => {
              if (lastResult) await navigator.clipboard.writeText(lastResult.output);
              el('statusText').textContent = 'Copied rendered output';
            });
            el('saveBtn').addEventListener('click', async () => {
              const name = prompt('Snippet name:', 'My Template');
              if (!name) return;
              const res = await fetch('/api/snippets', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ name, template: el('templateInput').value, context: el('contextInput').value })
              });
              const data = await res.json();
              snippets = data.snippets || [];
              await loadSnippets();
              el('snippetSelect').value = data.snippet.id;
            });
            el('deleteBtn').addEventListener('click', async () => {
              const id = el('snippetSelect').value;
              if (!id) return;
              await fetch('/api/snippets?id=' + encodeURIComponent(id), { method: 'DELETE' });
              el('templateInput').value = '';
              await loadSnippets();
            });
            el('themeBtn').addEventListener('click', () => {
              const root = document.documentElement;
              const next = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
              root.setAttribute('data-theme', next);
              localStorage.setItem('mf_theme', next);
            });
            const savedTheme = localStorage.getItem('mf_theme');
            if (savedTheme) document.documentElement.setAttribute('data-theme', savedTheme);

            document.querySelectorAll('.tab').forEach(btn => {
              btn.addEventListener('click', () => {
                document.querySelectorAll('.tab').forEach(b => b.classList.remove('active'));
                btn.classList.add('active');
                activeTab = btn.dataset.tab;
                renderActiveTab();
              });
            });

            el('helpBtn').addEventListener('click', () => el('helpModal').classList.add('open'));
            el('closeHelpBtn').addEventListener('click', () => el('helpModal').classList.remove('open'));
            document.addEventListener('keydown', (e) => {
              if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') { e.preventDefault(); renderNow(); }
              else if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') { e.preventDefault(); el('saveBtn').click(); }
              else if (e.key === '?' && document.activeElement.tagName !== 'TEXTAREA') { el('helpModal').classList.toggle('open'); }
              else if (e.key === 'Escape') { el('helpModal').classList.remove('open'); }
            });

            loadSnippets();
          </script>
        </body>
        </html>
      HTML
    end
  end
end
