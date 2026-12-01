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

    // The focus is taken from the deck, the corner buttons or nowhere, never
    // from a dialog or the Vollbild runway: whoever is in one stays there.
    function focusIsFree() {
      var el = document.activeElement;
      return !el || el === document.body || !!el.closest('.reveal, .controls-group');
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

    function name(dir, label, slide) {
      var target = heading(slide);
      target = target ? target.textContent.replace(/\s+/g, ' ').trim() : '';
      chevrons[dir].setAttribute('aria-label', target ? label + ': ' + target : label);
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

  function init() {
    var deck = Reveal.getRevealElement();
    deck.removeAttribute('role');
    var status = deck.querySelector('.aria-status');
    if (status) status.hidden = true;
    followWithFocus();
    var controls = deck.querySelector('.controls');
    if (controls) nameChevrons(controls);
  }

  if (Reveal.isReady()) init(); else Reveal.on('ready', init);
})();
