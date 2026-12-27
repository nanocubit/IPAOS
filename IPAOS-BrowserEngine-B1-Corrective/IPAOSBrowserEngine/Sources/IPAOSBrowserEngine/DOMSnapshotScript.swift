import Foundation

/// Скрипт выполняется только в именованном изолированном WKContentWorld, без eval.
/// Определяет:
///   __ipaosSnapshot(snapshotId) -> JSON-строка по контракту BrowserSnapshotPayload
///   __ipaosProbe(snapshotId, localId) -> JSON-строка LiveElementProbe (только чтение)
/// Действий (click/type/submit), сетевых вызовов и чтения значений полей здесь нет и не должно быть.
/// Ограничения: закрытые shadow roots, содержимое iframe, slot-распределение, designMode — не поддержаны.
/// Тексты и имена включают скрытый текст (textAlgorithm "text-nodes-bounded-v1").
enum DOMSnapshotScript {
    static let installer = #"""
    (() => {
      "use strict";
      if (globalThis.__ipaosSnapshot || globalThis.__ipaosInstallError) return;

      let NONCE;
      try {
        NONCE = Array.from(crypto.getRandomValues(new Uint8Array(16)),
          b => b.toString(16).padStart(2, "0")).join("");
        if (!NONCE) throw new Error("empty nonce");
      } catch (e) {
        globalThis.__ipaosInstallError = "nonce: " + String((e && e.message) || e);
        return;
      }

      const MAX_ELEMENTS = 1500, MAX_TEXT = 500, MAX_SCAN = 50000;
      let table = { snapshotId: null, nodes: new Map() };

      const SKIP = new Set(["script", "style", "noscript", "template"]);
      const BUTTON_INPUT = new Set(["button", "submit", "reset", "image"]);
      const TEXT_INPUT = new Set(["text", "search", "email", "tel", "url", "password", "number"]);
      const CONTENT_NAME = new Set(["button", "link", "heading", "option", "tab", "menuitem", "cell", "listitem"]);
      const INTERACTIVE = new Set(["link", "button", "textbox", "searchbox", "checkbox", "radio", "combobox",
        "option", "spinbutton", "slider", "tab", "menuitem", "switch", "menuitemcheckbox", "menuitemradio", "treeitem"]);
      const LANDMARK = new Set(["heading", "navigation", "main", "form", "image", "banner", "contentinfo",
        "search", "region", "dialog", "alertdialog", "alert"]);

      function boundedText(node) {
        const w = document.createTreeWalker(node, NodeFilter.SHOW_TEXT);
        let out = "";
        for (let t = w.nextNode(); t && out.length < MAX_TEXT; t = w.nextNode()) {
          const p = t.parentElement;
          if (p && SKIP.has(p.tagName.toLowerCase())) continue;
          out += " " + t.nodeValue;
        }
        return out.replace(/\s+/g, " ").trim().slice(0, MAX_TEXT);
      }

      function roleInfo(el) {
        const tag = el.tagName.toLowerCase();
        const explicit = (el.getAttribute("role") || "").trim().toLowerCase().split(/\s+/)[0].slice(0, 64);
        if (explicit) {
          return { role: (explicit === "presentation" || explicit === "none") ? "generic" : explicit, raw: explicit };
        }
        let role = "generic";
        if (tag === "a" && el.hasAttribute("href")) role = "link";
        else if (tag === "button") role = "button";
        else if (tag === "textarea") role = "textbox";
        else if (tag === "select") role = "combobox";
        else if (tag === "option") role = "option";
        else if (tag === "input") {
          const t = (el.getAttribute("type") || "text").toLowerCase();
          if (t === "checkbox") role = "checkbox";
          else if (t === "radio") role = "radio";
          else if (t === "search") role = "searchbox";
          else if (t === "number") role = "spinbutton";
          else if (t === "range") role = "slider";
          else if (BUTTON_INPUT.has(t)) role = "button";
          else if (t !== "hidden" && t !== "file") role = "textbox";
        }
        else if (/^h[1-6]$/.test(tag)) role = "heading";
        else if (tag === "img") role = "image";
        else if (tag === "nav") role = "navigation";
        else if (tag === "main") role = "main";
        else if (tag === "form") role = "form";
        else if (tag === "ul" || tag === "ol") role = "list";
        else if (tag === "li") role = "listitem";
        else if (tag === "table") role = "table";
        else if (tag === "tr") role = "row";
        else if (tag === "td" || tag === "th") role = "cell";
        return { role, raw: role };
      }

      // Атрибут contenteditable у самого элемента (для отбора кандидатов и определения editing host).
      function isEditableHost(el) {
        const ce = el.getAttribute("contenteditable");
        return ce !== null && ce.toLowerCase() !== "false";
      }

      function bucketOf(el, role) {
        if (INTERACTIVE.has(role) || isEditableHost(el)) return 0;
        if (LANDMARK.has(role) || el.hasAttribute("aria-label") || el.hasAttribute("aria-labelledby")) return 1;
        if (role !== "generic") return 2;
        return -1;
      }

      function isField(tag) { return tag === "input" || tag === "textarea" || tag === "select"; }

      function nameOf(el, tag, role) {
        const root = el.getRootNode();
        const labelledBy = el.getAttribute("aria-labelledby");
        if (labelledBy) {
          const parts = labelledBy.split(/\s+/).map(id => {
            const n = root && root.getElementById ? root.getElementById(id) : null;
            return n ? boundedText(n) : "";
          }).filter(Boolean);
          if (parts.length) return parts.join(" ").slice(0, MAX_TEXT);
        }
        const aria = el.getAttribute("aria-label");
        if (aria && aria.trim()) return aria.trim().slice(0, MAX_TEXT);
        if (el.labels && el.labels.length) {
          const v = Array.from(el.labels).map(boundedText).join(" ").trim();
          if (v) return v.slice(0, MAX_TEXT);
        }
        const type = (el.getAttribute("type") || "").toLowerCase();
        if (tag === "input" && BUTTON_INPUT.has(type)) {
          const v = el.getAttribute("value") || (type === "submit" ? "Submit" : type === "reset" ? "Reset" : "");
          if (v) return v.trim().slice(0, MAX_TEXT);
        }
        const alt = el.getAttribute("alt");
        if ((tag === "img" || tag === "area" || (tag === "input" && type === "image")) && alt && alt.trim()) {
          return alt.trim().slice(0, MAX_TEXT);
        }
        if (CONTENT_NAME.has(role) && !isField(tag)) {
          const t = boundedText(el);
          if (t) return t;
        }
        const title = el.getAttribute("title");
        if (title && title.trim()) return title.trim().slice(0, MAX_TEXT);
        const ph = el.getAttribute("placeholder");
        if (isField(tag) && ph && ph.trim()) return ph.trim().slice(0, MAX_TEXT);
        return "";
      }

      function visibleByStyle(el) {
        try {
          const s = getComputedStyle(el), r = el.getBoundingClientRect();
          return s.display !== "none" && s.visibility !== "hidden" && Number(s.opacity) !== 0 &&
            r.width > 0 && r.height > 0;
        } catch (e) { return false; }
      }

      // Подъём по составному дереву с переходом через границу shadow root к хосту.
      // Не учитывает slot-распределение: это ограничение.
      function closestComposed(el, selector) {
        for (let n = el; n; ) {
          if (n.matches && n.matches(selector)) return n;
          if (n.parentElement) n = n.parentElement;
          else {
            const r = n.getRootNode();
            n = (r instanceof ShadowRoot) ? r.host : null;
          }
        }
        return null;
      }

      // Три разных свойства; итог «доступен ли» вычисляет только Swift (isActionable).
      function availabilityOf(el) {
        let nativeDisabled = false;
        try { nativeDisabled = el.matches(":disabled"); } catch (e) {}
        return {
          nativeDisabled,
          ariaDisabled: closestComposed(el, '[aria-disabled="true"]') !== null,
          inert: closestComposed(el, "[inert]") !== null
        };
      }

      // editable: допустимая цель ввода. inEditableRegion: находится в редактируемой области.
      // Unresolved: designMode="on" делает редактируемым документ; editing host в этом режиме не определён.
      function editableInfo(el, tag) {
        let off = false;
        try { off = el.matches(":disabled"); } catch (e) {}
        const blocked = off || el.readOnly || el.getAttribute("aria-readonly") === "true";
        const region = el.isContentEditable === true;
        let target = false;
        if (!blocked) {
          if (tag === "textarea") target = true;
          else if (tag === "input") target = TEXT_INPUT.has((el.getAttribute("type") || "text").toLowerCase());
          else target = region && isEditableHost(el);
        }
        return { editable: target, inEditableRegion: region };
      }

      // Эвристика по type и autocomplete. НЕ классификация персональных данных:
      // произвольное текстовое поле с личными данными останется sensitive == false.
      function sensitiveOf(el) {
        const t = (el.getAttribute("type") || "").toLowerCase();
        const ac = (el.getAttribute("autocomplete") || "").toLowerCase();
        return t === "password" || /(^|\s)(current-password|new-password|one-time-code|cc-[a-z-]+)/.test(ac);
      }

      function collect(root, out, stats) {
        const w = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT);
        for (let el = w.nextNode(); el; el = w.nextNode()) {
          if (++stats.scanned > MAX_SCAN) { stats.scanTruncated = true; return; }
          const tag = el.tagName.toLowerCase();
          if (tag === "iframe" || tag === "frame") stats.frames++;
          if (SKIP.has(tag)) continue;
          const info = roleInfo(el);
          const bucket = bucketOf(el, info.role);
          if (bucket >= 0) out.push({ el, info, bucket, order: stats.order++ });
          if (el.shadowRoot) {
            stats.shadowRoots++;
            collect(el.shadowRoot, out, stats);
            if (stats.scanTruncated) return;
          }
        }
      }

      function describe(c, index) {
        const { el, info } = c;
        const tag = el.tagName.toLowerCase();
        const id = "n" + (index + 1);
        table.nodes.set(id, el);
        const sensitive = sensitiveOf(el);
        const ed = editableInfo(el, tag);
        const r = el.getBoundingClientRect();
        const text = (c.bucket < 2 && !isField(tag) && !sensitive) ? (boundedText(el) || null) : null;
        return {
          id,
          role: info.role,
          rawRole: info.raw,
          name: nameOf(el, tag, info.role),
          text,
          href: (typeof el.href === "string" && el.href.length <= 2048) ? el.href : null,
          inputType: (el.getAttribute("type") || "").slice(0, 32) || null,
          availability: availabilityOf(el),
          visibleByStyle: visibleByStyle(el),
          editable: ed.editable,
          inEditableRegion: ed.inEditableRegion,
          sensitive,
          rect: { x: r.x, y: r.y, width: r.width, height: r.height }
        };
      }

      globalThis.__ipaosSnapshot = (snapshotId) => {
        const out = [];
        const stats = { scanned: 0, order: 0, frames: 0, shadowRoots: 0, scanTruncated: false };
        table = { snapshotId, nodes: new Map() };
        collect(document, out, stats);
        const selected = out.slice()
          .sort((a, b) => a.bucket - b.bucket || a.order - b.order)
          .slice(0, MAX_ELEMENTS)
          .sort((a, b) => a.order - b.order);
        const elements = selected.map((c, i) => describe(c, i));
        return JSON.stringify({
          documentNonce: NONCE,
          url: location.href,
          title: (document.title || "").slice(0, 500),
          elements,
          truncated: out.length > MAX_ELEMENTS || stats.scanTruncated,
          candidateCount: out.length,
          framesObserved: stats.frames,
          shadowRootsVisited: stats.shadowRoots,
          scanTruncated: stats.scanTruncated
        });
      };

      // Только чтение состояния элемента из последнего снимка.
      globalThis.__ipaosProbe = (snapshotId, localId) => {
        if (table.snapshotId !== snapshotId) {
          return JSON.stringify({ status: "snapshotReplaced", documentNonce: NONCE, availability: null, isVisibleByStyle: null });
        }
        const el = table.nodes.get(localId);
        if (!el) {
          return JSON.stringify({ status: "unknown", documentNonce: NONCE, availability: null, isVisibleByStyle: null });
        }
        if (!el.isConnected) {
          return JSON.stringify({ status: "detached", documentNonce: NONCE, availability: null, isVisibleByStyle: null });
        }
        return JSON.stringify({
          status: "connected", documentNonce: NONCE,
          availability: availabilityOf(el), isVisibleByStyle: visibleByStyle(el)
        });
      };
    })();
    """#
}
