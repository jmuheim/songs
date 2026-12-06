// What a screen reader needs from the deck and reveal.js doesn't give it.
// Reveal is vendored unchanged, so all of it is done from here, on the page
// Reveal has built:
//
// - Reveal marks the deck role="application": every key is the page's, and a
//   screen reader stops offering its own ways to read (by line, by heading).
//   The role goes.
// - On every slide change Reveal copies the new slide's whole text into a live
//   region: a verse read out in one go, chords and next-line preview included,
//   with nothing to stop at or go back to. The region is hidden, and the focus
//   goes to the new slide's heading instead. The screen reader says where it
//   is, and reads on from there at its listener's pace.
// - With VoiceOver or TalkBack on, the swipes are the screen reader's, so the
//   chevrons are the only way to page. night.css keeps them in the page on a
//   touch screen, invisible. Here they get German names that say where they
//   lead, the order they are needed in (down first, right after the slide's
//   last line) and a landmark to jump to.
// - A dialog that closes gives the focus back to the button that opened it.
//   Chrome does that by itself; Safari gives a button no focus when it is
//   pressed, VoiceOver's double tap included, and had nothing to give back.
//
// See decisions/2026-11-29-a-screen-reader-reads-a-slide-from-its-heading.md.
(function () {
  if (!window.Reveal) return;

  function heading(slide) {
    return slide ? slide.querySelector('h1, h2') : null;
  }

  // ---- The focus goes to each new slide's heading ----
  function followWithFocus() {
    // A heading takes no focus by itself, so it gets a tabindex for as long as
    // it has the focus, and no longer: it is no Tab stop.
    var held = null;
    // Watches a slide that isn't fitted yet, see focusStart
    var unfitted = null;

    function release() {
      if (!held) return;
      held.removeEventListener('blur', onBlur);
      held.removeAttribute('tabindex');
      held.removeAttribute('data-slide-start');
      held = null;
    }

    // Not when only the window lost the focus: the heading is still the
    // page's active element then, and gets the focus back with the window.
    function onBlur() {
      if (document.activeElement !== held) release();
    }

    // The focus is taken from the deck, the corner buttons, a chord's
    // fingering (it closes as the slide changes) or nowhere, never from a
    // dialog or the Vollbild runway: whoever is in one stays there.
    function focusIsFree() {
      var el = document.activeElement;
      return !el || el === document.body || !!el.closest('.reveal, .controls-group, #chord-tooltip');
    }

    function focusStart() {
      if (unfitted) { unfitted.disconnect(); unfitted = null; }
      var slide = Reveal.getCurrentSlide();
      var start = heading(slide) || slide;
      if (!start || document.activeElement === start) return;
      // The last one explicitly: a heading on a slide Reveal has just made
      // inert loses the focus without a blur in some browsers.
      release();
      held = start;
      start.setAttribute('tabindex', '-1');
      start.setAttribute('data-slide-start', '');
      start.addEventListener('blur', onBlur);
      start.focus({ preventScroll: true });
      if (document.activeElement === start) return;
      release();

      // A slide Reveal shows for the first time (a jump from the table of
      // contents, mostly) is invisible until slide-zoom.js has fitted it
      // (night.css), and what is invisible takes no focus. slide-zoom.js
      // marks it in the same frame, and the focus follows then.
      var content = start.closest('.slide-content');
      if (!content || content.hasAttribute('data-fitted')) return;
      unfitted = new MutationObserver(function () {
        if (focusIsFree()) focusStart();
      });
      unfitted.observe(content, { attributes: true, attributeFilter: ['data-fitted'] });
    }

    // To the slide that is current now, not the event's: a live scroll's
    // snap-back changes the slide again while this one is still being
    // handled. A follower's slide changes arrive here too.
    Reveal.on('slidechanged', function () {
      if (focusIsFree()) focusStart();
    });

    // 📖 on the table of contents itself changes no slide. Looked at once the
    // click is through: body-controls.html's own handler may come after this.
    var tocLink = document.getElementById('go-to-toc');
    if (tocLink) {
      tocLink.addEventListener('click', function (e) {
        setTimeout(function () { if (e.defaultPrevented) focusStart(); }, 0);
      });
    }
    return focusStart;
  }

  // ---- The chevrons ----
  function nameChevrons(controls) {
    var ORDER = ['down', 'up', 'right', 'left'];
    var chevrons = {};
    ORDER.forEach(function (dir) { chevrons[dir] = controls.querySelector('.navigate-' + dir); });

    // A landmark of their own, in the order they are needed. Reveal keeps its
    // references to the buttons, and its CSS finds them at any depth. The
    // <aside> around them would be a second landmark (complementary).
    var nav = document.createElement('nav');
    nav.setAttribute('aria-label', 'Blättern');
    ORDER.forEach(function (dir) { nav.appendChild(chevrons[dir]); });
    controls.setAttribute('role', 'none');
    controls.appendChild(nav);

    // Named by a text of their own, not an aria-label, which is a string
    // alone: a song's title in it keeps its language (`lang`,
    // inject_song_languages in build_helpers.rb), for a screen reader's voice
    var names = {};
    ORDER.forEach(function (dir) {
      chevrons[dir].removeAttribute('aria-label');
      names[dir] = document.createElement('span');
      names[dir].className = 'visually-hidden';
      chevrons[dir].appendChild(names[dir]);
    });

    function name(dir, label, slide) {
      var target = heading(slide);
      var text = target ? target.textContent.replace(/\s+/g, ' ').trim() : '';
      if (!text) { names[dir].textContent = label; return; }
      var title = document.createElement('span');
      title.textContent = text;
      if (target.lang) title.lang = target.lang;
      names[dir].replaceChildren(label + ': ', title);
    }

    // A stack is a song if its title slide has a ❤️ to wish for it with
    // (inject_song_wishes, build_helpers.rb). The table of contents has them
    // too, one a row, but no slides of its own.
    function isSong(stack) {
      return !!(stack && stack.querySelector(':scope > section button.song-wish'));
    }

    // Reveal names them once, in English, and not by where they lead
    function update() {
      var at = Reveal.getIndices();
      var stacks = Reveal.getHorizontalSlides();
      var parts = stacks[at.h] ? stacks[at.h].querySelectorAll(':scope > section') : [];
      var next = stacks[at.h + 1], previous = stacks[at.h - 1];
      name('down', 'Weiter', parts[at.v + 1]);
      name('up', 'Zurück', parts[at.v - 1]);
      name('right', isSong(next) ? 'Nächstes Lied' : 'Nächste Seite', next);
      name('left', isSong(previous) ? 'Vorheriges Lied' : 'Vorherige Seite', previous);
    }
    update();
    Reveal.on('slidechanged', update);
  }

  // ---- A dialog gives the focus back to what opened it ----
  // Every <dialog> in the page, wherever it is: the „Lieder von" dialog comes
  // after this script, and isn't there yet as it starts, so the whole document
  // is watched. Chrome gives the focus back by itself, to
  // whatever had it before; Safari gives a pressed button no focus, VoiceOver's
  // double tap included, so it had nothing to give back. `toSlide` takes the
  // focus to the current slide's heading.
  function returnFocusFromDialogs(toSlide) {
    // The button just pressed: Safari's active element can't say
    var pressed = null;
    document.addEventListener('click', function (e) {
      pressed = e.target.closest ? e.target.closest('button, a') : null;
      setTimeout(function () { pressed = null; }, 0);
    }, true);

    var openers = new WeakMap();
    var last = null;           // where the dialog opened last goes back to
    var closedAt = -Infinity;  // when one last closed

    // One errand, one way back. A dialog opened from a button outside any
    // dialog goes back to it. One opened from another's button (🔥 › 🔑,
    // ⚙️ › Hintergrund), or by itself as another closes (a login's „Lieder
    // von", then its QR code), goes back where that one would have. One that
    // opens by itself with none before it (a guest's invitation) has nowhere
    // to go back to. A single observer, so its records come in the order the
    // dialogs opened and closed.
    new MutationObserver(function (records) {
      records.forEach(function (record) {
        var dialog = record.target;
        if (dialog.localName !== 'dialog') return;
        if (record.oldValue !== null) { closedAt = Date.now(); return; }
        var opener = pressed && !pressed.closest('dialog') ? pressed
          : (pressed || Date.now() - closedAt < 1000 ||
             Array.prototype.some.call(document.querySelectorAll('dialog[open]'), function (d) { return d !== dialog; })) ? last : null;
        openers.set(dialog, opener);
        last = opener;
      });
    }).observe(document.body, { subtree: true, attributes: true, attributeFilter: ['open'], attributeOldValue: true });

    // A dialog's close doesn't bubble, but it passes the document on its way
    document.addEventListener('close', function (e) {
      var dialog = e.target;
      if (dialog.localName !== 'dialog') return;
      // Not out of the next dialog (one of its own, like the Vollbild
      // runway, which ⚙️'s menu opens as it closes), nor off a slide's
      // heading the deck moved to meanwhile (the live scroll ended).
      // Otherwise even where the browser has given the focus back: to what
      // had it before the errand, which, with a pressed button never
      // focused, is the wrong one
      var el = document.activeElement;
      if (el && (el.closest('dialog[open], [role="dialog"]:not([hidden])') || el.hasAttribute('data-slide-start'))) return;
      var to = openers.get(dialog);
      if (to && to !== el) to.focus({ preventScroll: true });
      // Nowhere to go back to, or no way there (a link on a slide the deck
      // has left, 📖 hidden in a live scroll): the slide's heading
      if (focusIsLost()) toSlide();
    }, true);

    function focusIsLost() {
      var el = document.activeElement;
      var dialog = el && el.closest('dialog');
      return !el || el === document.body || !!(dialog && !dialog.open);
    }
  }

  function init() {
    var deck = Reveal.getRevealElement();
    deck.removeAttribute('role');
    var status = deck.querySelector('.aria-status');
    if (status) status.hidden = true;
    returnFocusFromDialogs(followWithFocus());
    var controls = deck.querySelector('.controls');
    if (controls) nameChevrons(controls);
  }

  if (Reveal.isReady()) init(); else Reveal.on('ready', init);
})();
