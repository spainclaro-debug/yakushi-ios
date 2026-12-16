/*
 * migration_sort.js -- Yakushi / Tanoshi web UI 0.16.19 DOM sorting shim.
 *
 * The 0.16.19 WASM web UI renders two source lists in the order the server
 * hands them over (installedSources / library group order), and its migration
 * page groups library manga by source id. The server-side alphabetical sort
 * of installedSources cannot reorder the settings/migrate source groups, so
 * this shim sorts them in the DOM. It also sorts the two migration pickers.
 *
 * What it sorts (and nothing else):
 *   1. /settings/migrate source-group sections, by their <h3> source name.
 *      Groups are the <div> wrappers that directly contain the <h3> header
 *      and a <ul class="list group"> manga list; only those group <div>s are
 *      moved (via appendChild), so the manga lists and their event listeners
 *      are preserved. Other siblings in the container are left in place.
 *   2. The "Choose destination source" modal's <ul class="list group"> source
 *      rows, by the source name in each row's <span> (the row's "Select"
 *      button is kept).
 *   3. The "Migrate manga to source" modal's source <button class="action-button">
 *      buttons (the manga page modal, div.migrate-modal), by button text.
 *      The "Cancel" button is outside that button group and is not moved.
 *
 * Safety properties:
 *   - Plain ES5-compatible browser JS, no dependencies.
 *   - Idempotent: a second copy of the script does nothing
 *     (window.__yakushiMigrationSortInstalled guard).
 *   - Node reordering only; nodes are never rebuilt or cloned, so Yew/wasm
 *     event handlers stay attached.
 *   - MutationObserver + debounce + re-entrancy/disconnect guard. DOM is
 *     mutated only while the observer is disconnected, and only when the
 *     order actually differs, so the shim cannot loop.
 *   - Safe at document start (e.g. WKWebView user script / CDP
 *     Page.addScriptToEvaluateOnNewDocument) and after load (defer or
 *     execute_script): it waits for DOMContentLoaded if needed and scans
 *     immediately once the DOM is ready.
 *   - Route check: source-group sorting only runs on /settings/migrate;
 *     picker sorting only acts inside the two migration modals. Pinned
 *     source order (catalogue), library order, and every other list are
 *     never touched.
 *   - Names compare with String.prototype.localeCompare using
 *     {sensitivity: "base"} (case-insensitive, accent-insensitive). Equal
 *     names keep their existing relative order (stable sort), and an
 *     already alphabetical DOM is not touched.
 *   - Works whether or not the server already returns installedSources in
 *     alphabetical order.
 *
 * Test/debug hooks (read-only for the page; harmless if left in):
 *   window.__yakushiMigrationSort = {installed, version, run, state}
 *   window.__yakushiMigrationSortInstalled === true
 *   state = {runs, groupSorts, destinationSorts, mangaModalSorts, lastError}
 *   Set window.__yakushiMigrationSortDebug = true before loading to have
 *   sort errors logged with console.warn (silent by default so the shim
 *   never adds console errors).
 */
(function () {
  "use strict";

  if (window.__yakushiMigrationSortInstalled) {
    return;
  }
  window.__yakushiMigrationSortInstalled = true;

  var VERSION = "1.0.0";
  var NAME_OPTIONS = { sensitivity: "base" };
  var DEBOUNCE_MS = 50;
  var observer = null;
  var timer = null;
  var running = false;
  var started = false;
  var state = {
    runs: 0,
    groupSorts: 0,
    destinationSorts: 0,
    mangaModalSorts: 0,
    lastError: null
  };

  function normalize(value) {
    return String(value == null ? "" : value).replace(/\s+/g, " ").trim();
  }

  function compareNames(a, b) {
    // Case-insensitive (and accent-insensitive) alphabetical order.
    return a.localeCompare(b, undefined, NAME_OPTIONS);
  }

  function isMigrateRoute() {
    // SPA route. Accept /settings/migrate and /settings/migrate/.
    return /^\/settings\/migrate\/?$/.test(window.location.pathname);
  }

  function hasClass(el, name) {
    return !!(el && el.classList && el.classList.contains(name));
  }

  function childrenArray(el) {
    return Array.prototype.slice.call(el.children);
  }

  function sameNodeOrder(current, sorted) {
    if (current.length !== sorted.length) {
      return false;
    }
    for (var i = 0; i < current.length; i++) {
      if (current[i] !== sorted[i]) {
        return false;
      }
    }
    return true;
  }

  /* ------------------------------------------------------------------ *
   * 1. /settings/migrate source-group sections
   *
   * Observed 0.16.19 DOM (0.16.19 Android dist, Yakushi web UI):
   *   <div>                                      <- group container
   *     <div style="margin-bottom: 1rem;">      <- one source group
   *       <div style="display:flex; ...">       <- header
   *         <h3>Mangadex</h3>
   *         <span>1</span>                      <- manga count
   *       </div>
   *       <ul class="list group">
   *         <li class="list-item">...<button>Migrate</button></li>
   *       </ul>
   *     </div>
   *     ...
   *   </div>
   *
   * A group is recognized structurally, not by styling: its direct children
   * must include the header with the <h3>, and a <ul class="list group">.
   * The common parent of the groups is the container; only group nodes are
   * permuted, every other child of the container keeps its slot.
   * ------------------------------------------------------------------ */
  function collectMigrateGroups() {
    var headings = document.querySelectorAll("h3");
    var entries = [];
    var seen = [];
    var containers = [];

    for (var i = 0; i < headings.length; i++) {
      var h3 = headings[i];
      var name = normalize(h3.textContent);
      if (!name) {
        continue;
      }
      var header = h3.parentElement;
      if (!header) {
        continue;
      }
      var group = header.parentElement;
      if (!group || !group.parentElement) {
        continue;
      }
      if (seen.indexOf(group) !== -1) {
        continue;
      }
      // The h3 must be in the group's header and the group must own a
      // "list group" <ul>. This excludes modal headings and other h3s.
      var hasList = false;
      for (var j = 0; j < group.children.length; j++) {
        var child = group.children[j];
        if (child.tagName === "UL" && hasClass(child, "list") && hasClass(child, "group")) {
          hasList = true;
          break;
        }
      }
      if (!hasList) {
        continue;
      }
      seen.push(group);
      entries.push({ node: group, name: name, container: group.parentElement });
      if (containers.indexOf(group.parentElement) === -1) {
        containers.push(group.parentElement);
      }
    }

    return { entries: entries, containers: containers };
  }

  function sortMigrateGroups() {
    if (!isMigrateRoute()) {
      return false;
    }
    var collected = collectMigrateGroups();
    if (collected.entries.length < 2) {
      return false;
    }
    var moved = false;

    for (var c = 0; c < collected.containers.length; c++) {
      var container = collected.containers[c];
      var entries = [];
      for (var e = 0; e < collected.entries.length; e++) {
        if (collected.entries[e].container === container) {
          entries.push(collected.entries[e]);
        }
      }
      if (entries.length < 2) {
        continue;
      }

      var sortedEntries = entries.slice().sort(function (a, b) {
        return compareNames(a.name, b.name);
      });

      // Build the desired child order: group children are replaced by the
      // sorted groups in their slots; all non-group children stay put.
      var children = childrenArray(container);
      var groupNodes = [];
      for (var g = 0; g < entries.length; g++) {
        groupNodes.push(entries[g].node);
      }
      var desired = [];
      var nextSorted = 0;
      for (var k = 0; k < children.length; k++) {
        var childNode = children[k];
        if (groupNodes.indexOf(childNode) !== -1) {
          desired.push(sortedEntries[nextSorted].node);
          nextSorted++;
        } else {
          desired.push(childNode);
        }
      }
      if (sameNodeOrder(children, desired)) {
        continue;
      }
      // Reorder existing nodes only. appendChild moves the node and keeps
      // its listeners and children; nothing is cloned or re-rendered.
      for (var m = 0; m < desired.length; m++) {
        container.appendChild(desired[m]);
      }
      moved = true;
    }

    if (moved) {
      state.groupSorts++;
    }
    return moved;
  }

  /* ------------------------------------------------------------------ *
   * 2. "Choose destination source" modal (on /settings/migrate)
   *
   * Observed DOM:
   *   <div style="position: fixed; inset: 0; background: rgba(0,0,0,0.5); z-index: 9999;">
   *     <div style="... modal ...">
   *       <h3 style="margin: 0 0 0.25rem;">Choose destination source</h3>
   *       <div>Migrate: Test Mangadex</div>
   *       <div style="height: 0.75rem;"></div>
   *       <ul class="list group">
   *         <li class="list-item">
   *           <div><img ...><span>Guya</span></div>
   *           <button>Select</button>
   *         </li>
   *         ...
   *       </ul>
   *       <div ...><button>Cancel</button></div>
   *     </div>
   *   </div>
   *
   * Rows are sorted by the row's source name <span>; the modal itself is
   * located by its heading text, so no other ul.list.group can match.
   * ------------------------------------------------------------------ */
  function sortListRowsByName(ul, getName) {
    var rows = [];
    for (var i = 0; i < ul.children.length; i++) {
      var li = ul.children[i];
      if (li.tagName !== "LI") {
        return false; // unexpected structure: leave it alone
      }
      var name = getName(li);
      if (!name) {
        return false; // not a source row list: leave it alone
      }
      rows.push({ node: li, name: name });
    }
    if (rows.length < 2) {
      return false;
    }
    var sorted = rows.slice().sort(function (a, b) {
      return compareNames(a.name, b.name);
    });
    var current = rows.map(function (row) {
      return row.node;
    });
    var target = sorted.map(function (row) {
      return row.node;
    });
    if (sameNodeOrder(current, target)) {
      return false;
    }
    // Only <li> children and nothing else were moved.
    for (var j = 0; j < target.length; j++) {
      ul.appendChild(target[j]);
    }
    return true;
  }

  function sourceNameFromSpan(li) {
    var spans = li.querySelectorAll("span");
    for (var i = 0; i < spans.length; i++) {
      var name = normalize(spans[i].textContent);
      if (name) {
        return name;
      }
    }
    return "";
  }

  function sortDestinationModal() {
    var headings = document.querySelectorAll("h3");
    var moved = false;
    var looked = 0;
    for (var i = 0; i < headings.length; i++) {
      var h3 = headings[i];
      if (normalize(h3.textContent) !== "Choose destination source") {
        continue;
      }
      var modal = h3.parentElement;
      if (!modal) {
        continue;
      }
      var lists = modal.querySelectorAll("ul.list.group");
      for (var j = 0; j < lists.length; j++) {
        looked++;
        if (sortListRowsByName(lists[j], sourceNameFromSpan)) {
          moved = true;
        }
      }
    }
    if (moved) {
      state.destinationSorts++;
    }
    return moved;
  }

  /* ------------------------------------------------------------------ *
   * 3. "Migrate manga to source" modal (manga detail page)
   *
   * Observed DOM:
   *   <div class="migrate-modal" style="position: fixed; ...; z-index: 120;">
   *     <div style="...">
   *       <div style="font-size: large; font-weight: bold;">Migrate manga to source</div>
   *       <div style="overflow-y: auto;">
   *         <button class="action-button" style="display:block; ...">Mangadex</button>
   *         ... one per installed source (the current source is included) ...
   *       </div>
   *       <button style="margin-top: 0.5rem;">Cancel</button>
   *     </div>
   *   </div>
   *
   * The source buttons are the direct children of the scroll container and
   * carry class "action-button". "Cancel" is outside that container and is
   * never selected. Button order is not touched unless the wrapper's element
   * children are exactly those buttons.
   * ------------------------------------------------------------------ */
  function sourceButtonsInModal(modal) {
    var buttons = modal.querySelectorAll("button.action-button");
    if (buttons.length >= 2) {
      return Array.prototype.slice.call(buttons);
    }
    // Fallback: direct button children of an overflow-y auto/scroll container.
    var divs = modal.querySelectorAll("div");
    for (var i = 0; i < divs.length; i++) {
      var div = divs[i];
      var style = null;
      try {
        style = window.getComputedStyle(div);
      } catch (e) {
        style = null;
      }
      if (style && (style.overflowY === "auto" || style.overflowY === "scroll")) {
        var direct = [];
        for (var j = 0; j < div.children.length; j++) {
          if (div.children[j].tagName === "BUTTON") {
            direct.push(div.children[j]);
          }
        }
        if (direct.length >= 2) {
          return direct;
        }
      }
    }
    return [];
  }

  function sortMangaMigrateModal() {
    var modals = document.querySelectorAll(".migrate-modal");
    var moved = false;
    for (var i = 0; i < modals.length; i++) {
      var buttons = sourceButtonsInModal(modals[i]);
      if (buttons.length < 2) {
        continue;
      }
      var parent = buttons[0].parentElement;
      if (!parent) {
        continue;
      }
      // Refuse unless the button group is the whole content of its parent
      // (so re-appending buttons cannot move unrelated elements).
      if (parent.children.length !== buttons.length) {
        continue;
      }
      var rows = [];
      var valid = true;
      for (var b = 0; b < buttons.length; b++) {
        if (buttons[b].parentElement !== parent) {
          valid = false;
          break;
        }
        var name = normalize(buttons[b].textContent);
        if (!name) {
          valid = false;
          break;
        }
        rows.push({ node: buttons[b], name: name });
      }
      if (!valid || rows.length < 2) {
        continue;
      }
      var sorted = rows.slice().sort(function (a, b) {
        return compareNames(a.name, b.name);
      });
      var current = rows.map(function (row) {
        return row.node;
      });
      var target = sorted.map(function (row) {
        return row.node;
      });
      if (sameNodeOrder(current, target)) {
        continue;
      }
      for (var s = 0; s < target.length; s++) {
        parent.appendChild(target[s]);
      }
      moved = true;
    }
    if (moved) {
      state.mangaModalSorts++;
    }
    return moved;
  }

  /* ------------------------------------------------------------------ *
   * Driver: run once now, then debounced on DOM additions.
   * ------------------------------------------------------------------ */
  function run() {
    if (running) {
      return;
    }
    running = true;
    if (observer) {
      // Do not observe our own reordering; this also prevents a feedback
      // loop if the page reacts to the moves.
      observer.disconnect();
    }
    try {
      state.runs++;
      sortMigrateGroups();
      sortDestinationModal();
      sortMangaMigrateModal();
    } catch (err) {
      // Never let the shim break the app. Silent unless explicitly debugging.
      state.lastError = String(err && err.stack ? err.stack : err);
      if (window.__yakushiMigrationSortDebug === true) {
        try {
          console.warn("[migration_sort] " + state.lastError);
        } catch (e) {
          /* ignore */
        }
      }
    } finally {
      if (observer) {
        observer.observe(document.documentElement, {
          childList: true,
          subtree: true
        });
      }
      running = false;
    }
  }

  function schedule() {
    if (timer !== null) {
      return;
    }
    timer = window.setTimeout(function () {
      timer = null;
      run();
    }, DEBOUNCE_MS);
  }

  function start() {
    if (started) {
      return;
    }
    started = true;
    run();
    observer = new MutationObserver(schedule);
    observer.observe(document.documentElement, {
      childList: true,
      subtree: true
    });
  }

  window.__yakushiMigrationSort = {
    installed: true,
    version: VERSION,
    run: run,
    state: state
  };

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start, { once: true });
  } else {
    start();
  }
})();
