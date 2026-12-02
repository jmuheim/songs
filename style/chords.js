(function () {
  // Fallback fingerings (E A D G B e; x = muted, 0 = open) for chords that
  // don't have an author-curated voicing in the song's own "Spielhinweise" legend.
  var DEFAULT_CHORDS = {
    'A':      'x 0 2 2 2 0',
    'A7':     'x 0 2 0 2 0',
    'Am':     'x 0 2 2 1 0',
    'Am7':    'x 0 2 0 1 0',
    'B':      'x 2 4 4 4 2',
    'B7':     'x 2 1 2 0 2',
    'Bb':     'x 1 3 3 3 1',
    'Bdim':   'x 2 3 4 3 x',
    'Bm':     'x 2 4 4 3 2',
    'C':      'x 3 2 0 1 0',
    'C7':     'x 3 2 3 1 0',
    'D':      'x x 0 2 3 2',
    'D+':     'x x 0 3 3 2',
    'D7':     'x x 0 2 1 2',
    'D7sus4': 'x x 0 2 1 3',
    'Dm':     'x x 0 2 3 1',
    'Dm6':    'x x 0 2 0 1',
    'Dm7':    'x x 0 2 1 1',
    'Dsus2':  'x x 0 2 3 0',
    'E':      '0 2 2 1 0 0',
    'E7':     '0 2 0 1 0 0',
    'Eb':     'x 6 8 8 8 6',
    'Em':     '0 2 2 0 0 0',
    'Em7':    '0 2 0 0 0 0',
    'Esus4':  '0 2 2 2 0 0',
    'F':      '1 3 3 2 1 1',
    'F#':     '2 4 4 3 2 2',
    'F#m':    '2 4 4 2 2 2',
    'FM7':    'x x 3 2 1 0',
    'Fadd9':  'x x 3 2 1 3',
    'G':      '3 2 0 0 0 3',
    'G#m':    '4 6 6 4 4 4',
    'G5':     '3 5 x x x x',
    'G6':     '3 2 0 0 0 0',
    'G7':     '3 2 0 0 0 1',
    'G7sus4': '3 3 0 0 1 1',
    'Gm':     '3 5 5 3 3 3'
  };

  // Ukulele fingerings (G C E A, standard re-entrant soprano tuning) for the
  // same chord names as DEFAULT_CHORDS above. Songs only ever document their
  // own voicings for guitar (see parseSongChords), so this dictionary is the
  // sole ukulele source — there is no per-song override to prefer.
  // Source: https://ukulele-chords.com (cross-checked against the raw page,
  // not an AI summary of it).
  var UKULELE_CHORDS = {
    'A':      '2 1 0 0',
    'A7':     '0 1 0 0',
    'Am':     '2 0 0 0',
    'Am7':    '0 0 0 0',
    'B':      '4 3 2 2',
    'B7':     '2 3 2 2',
    'Bb':     '3 2 1 1',
    'Bdim':   '4 2 1 2',
    'Bm':     '4 2 2 2',
    'C':      '0 0 0 3',
    'C7':     '0 0 0 1',
    'D':      '2 2 2 0',
    'D+':     '3 2 2 1',
    'D7':     '2 2 2 3',
    'D7sus4': '2 2 3 3',
    'Dm':     '2 2 1 0',
    'Dm6':    '2 2 1 2',
    'Dm7':    '2 2 1 3',
    'Dsus2':  '2 2 0 0',
    'E':      '1 4 0 2',
    'E7':     '1 2 0 2',
    'Eb':     '3 3 3 1',
    'Em':     '0 4 3 2',
    'Em7':    '0 2 0 2',
    'Esus4':  '4 4 0 0',
    'F':      '2 0 1 0',
    'F#':     '3 1 2 1',
    'F#m':    '2 1 2 0',
    'FM7':    '2 4 1 3',
    'Fadd9':  '0 0 1 0',
    'G':      '0 2 3 2',
    'G#m':    '4 3 4 2',
    'G5':     'x 2 3 5',
    'G6':     '0 2 0 2',
    'G7':     '0 2 1 2',
    'G7sus4': '0 2 1 3',
    'Gm':     '0 2 3 1'
  };

  var SPECIAL_TEXT = {
    'X': 'Stop playing / percussive hit — no chord'
  };

  // Parses "ChordName |fret fret fret fret fret fret| optional hint" lines
  // out of a song's own <pre><code> legend blocks (see e.g. "Spielhinweise"
  // sections), so the tooltip reuses the exact voicing the author picked
  // for that song instead of a generic default.
  // A song's Spielhinweise are in its „Infos über das Lied" dialog, which ℹ️
  // on its title slide opens (inject_song_infos in build_helpers.rb).
  function parseSongChords(songSection) {
    var map = {};
    var prevBase = null;
    if (!songSection) return map;
    var info = songSection.querySelector('button.song-info');
    info = info && document.getElementById(info.getAttribute('aria-controls'));
    var blocks = Array.prototype.slice.call(songSection.querySelectorAll('pre code'))
      .concat(info ? Array.prototype.slice.call(info.querySelectorAll('pre code')) : []);
    for (var b = 0; b < blocks.length; b++) {
      var lines = blocks[b].textContent.split('\n');
      for (var i = 0; i < lines.length; i++) {
        var m = lines[i].match(/^\s*([^|]*)\|([^|]+)\|\s*(.*)$/);
        if (!m) continue;
        var name = m[1].trim();
        var fretsRaw = m[2].trim();
        var note = m[3].trim();
        var tokens = fretsRaw.split(/[\s=]+/).filter(Boolean);
        var valid = tokens.length === 6 && tokens.every(function (t) { return /^[xX]$|^\d{1,2}$/.test(t); });
        if (!valid) continue;
        if (name.charAt(0) === '(' && prevBase) {
          name = prevBase + name;
        } else if (name) {
          prevBase = name.replace(/\(.*\)$/, '');
        }
        if (!name) continue;
        map[name] = { tab: fretsRaw, note: note || null };
      }
    }
    return map;
  }

  function lookupChord(chordName, songSection) {
    if (SPECIAL_TEXT[chordName]) return { text: SPECIAL_TEXT[chordName] };
    var songChord = parseSongChords(songSection)[chordName];
    var result = songChord || (DEFAULT_CHORDS[chordName] ? { tab: DEFAULT_CHORDS[chordName] } : null);
    if (!result) return null;
    if (UKULELE_CHORDS[chordName]) result.ukulele = UKULELE_CHORDS[chordName];
    return result;
  }

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text != null) node.textContent = text;
    return node;
  }

  // Spaces, not a literal count: Array(n + 1).join(' ') is the idiom this
  // file already uses to get n spaces without a trailing one.
  function spaces(n) { return new Array(n + 1).join(' '); }

  function padEnd(str, len) {
    return str.length < len ? str + spaces(len - str.length) : str;
  }

  // The guitar block carries the chord name, so its own rows (including the
  // "Gitarre:" label) are indented by that name's width — the same pad the
  // chord row needs anyway to line its "Name |" up under the header's
  // opening pipe.
  function guitarBlock(chordName, tab) {
    var pad = spaces(chordName.length + 1);
    return [
      pad + 'Gitarre:',
      pad + '|E A D G B e|',
      pad + '|-----------|',
      chordName + ' |' + tab + '|'
    ];
  }

  // The ukulele block never repeats the chord name — that'd be redundant
  // next to the guitar column that already carries it — so its four rows
  // are already each other's width and need no pad of their own.
  function ukuleleBlock(tab) {
    return ['Ukulele:', '|G C E A|', '|-------|', '|' + tab + '|'];
  }

  // Columns sit this many spaces apart — enough to read as two separate
  // blocks, not so wide the tooltip outgrows a landscape phone.
  var COLUMN_GAP = 2;

  // A tab as a screen reader goes through it, a string at a time: the tab
  // itself is columns of characters („x 0 2 2 1 0"), read out as a jumble.
  // In English, like the chords' own names (chord_buttons) and the book's
  // playing directions.
  var GUITAR_STRINGS = ['low E', 'A', 'D', 'G', 'B', 'high E'];
  var UKULELE_STRINGS = ['G', 'C', 'E', 'A'];

  function spokenStrings(label, names, tab) {
    var frets = tab.split(/[\s=]+/);
    var list = el('ul');
    list.lang = 'en';
    names.forEach(function (name, i) {
      var fret = frets[i];
      list.appendChild(el('li', null, name + ': ' + (/^x$/i.test(fret) ? 'muted' : fret === '0' ? 'open' : 'fret ' + fret)));
    });
    var part = el('div');
    part.appendChild(el('p', null, label));
    part.appendChild(list);
    return part;
  }

  function buildTooltipContent(chordName, result) {
    var pre = el('pre');
    var code = el('code');
    pre.appendChild(code);
    // For the eye; a screen reader gets the same string by string
    var spoken = null;

    if (!result) {
      code.textContent = chordName + ': kein Griffbild hinterlegt';
    } else if (result.text) {
      code.textContent = chordName + ': ' + result.text;
    } else {
      var guitarLines = guitarBlock(chordName, result.tab);
      var lines;
      if (result.ukulele) {
        var ukuleleLines = ukuleleBlock(result.ukulele);
        var colWidth = Math.max.apply(null, guitarLines.map(function (l) { return l.length; })) + COLUMN_GAP;
        lines = guitarLines.map(function (l, i) { return padEnd(l, colWidth) + ukuleleLines[i]; });
      } else {
        lines = guitarLines;
      }
      // The note comes from a song's own Spielhinweise legend (see
      // parseSongChords) and describes that guitar voicing specifically, so
      // it runs full-width below both columns rather than inside either.
      if (result.note) lines.push('', result.note);
      code.textContent = lines.join('\n');

      pre.setAttribute('aria-hidden', 'true');
      spoken = el('div', 'visually-hidden');
      spoken.appendChild(spokenStrings('Gitarre:', GUITAR_STRINGS, result.tab));
      if (result.ukulele) spoken.appendChild(spokenStrings('Ukulele:', UKULELE_STRINGS, result.ukulele));
      if (result.note) spoken.appendChild(el('p', null, result.note));
    }

    var frag = document.createDocumentFragment();
    frag.appendChild(pre);
    if (spoken) frag.appendChild(spoken);
    return frag;
  }

  // ---- How the chords sit in a line ----
  // Two of the reader's settings (⚙️, kept by body-controls.html):
  // „Akkorde innerhalb eines Worts erlauben" off moves a chord from the middle
  // of a word to its start, the word whole again: a screen reader stressed a
  // word cut in two wrongly, and the eye stumbles over it too. „Griffbild beim
  // Antippen eines Akkords" off makes the chords part of their line rather
  // than buttons: a screen reader reads a line in one go, the chords' names in
  // it, where it stopped at every chord. Both are worked from each line's
  // markup as built, kept aside, so either can be undone.
  var LETTER_END = /\p{L}$/u, LETTER_START = /^\p{L}/u, WORD_END = /[\p{L}'’-]+$/u;
  var lines = null;

  function toWordStarts(line) {
    Array.prototype.forEach.call(line.querySelectorAll('button.chord'), function (chord) {
      var before = chord.previousSibling, after = chord.nextSibling;
      if (!before || before.nodeType !== 3 || !LETTER_END.test(before.data)) return;
      if (!after || after.nodeType !== 3 || !LETTER_START.test(after.data)) return;
      var start = before.data.length - before.data.match(WORD_END)[0].length;
      var word = start ? before.splitText(start) : before;
      word.parentNode.insertBefore(chord, word);
    });
    line.normalize();
  }

  function intoTheLine(line) {
    Array.prototype.forEach.call(line.querySelectorAll('button.chord'), function (chord) {
      var code = chord.querySelector('code');
      code.setAttribute('aria-hidden', 'true');
      var name = el('span', 'visually-hidden chord-spoken', ' ' + chord.getAttribute('aria-label') + ' ');
      name.lang = 'en';
      chord.replaceWith(code, name);
    });
    // One line, one stop for VoiceOver (role="text", WebKit's own): the runs
    // of the paragraph between its <br>s
    var run = [];
    function wrap() {
      if (!run.length) return;
      var text = el('span');
      text.setAttribute('role', 'text');
      run[0].parentNode.insertBefore(text, run[0]);
      run.forEach(function (node) { text.appendChild(node); });
      run = [];
    }
    Array.prototype.slice.call(line.childNodes).forEach(function (node) {
      if (node.nodeName === 'BR') wrap(); else run.push(node);
    });
    wrap();
  }

  function opensTooltip(chord) {
    chord.setAttribute('aria-expanded', 'false');
    chord.setAttribute('aria-controls', 'chord-tooltip');
  }

  // { inWord, fingerings }: both true is the book as built
  function lay(how) {
    if (!lines) {
      if (how.inWord && how.fingerings) return;
      lines = [];
      Array.prototype.forEach.call(document.querySelectorAll('.reveal .slides button.chord'), function (chord) {
        var line = chord.closest('p, li');
        if (line && !lines.some(function (l) { return l.el === line; })) lines.push({ el: line, html: line.innerHTML });
      });
    }
    lines.forEach(function (line) {
      line.el.innerHTML = line.html;
      if (!how.inWord) toWordStarts(line.el);
      if (!how.fingerings) intoTheLine(line.el);
      Array.prototype.forEach.call(line.el.querySelectorAll('button.chord'), opensTooltip);
    });
  }

  // Kept on the device: mostly a screen reader's settings, which its user
  // should have to make only once
  var STORED = { inWord: 'chords-in-words', fingerings: 'chord-fingerings' };
  function stored() {
    var how = {};
    Object.keys(STORED).forEach(function (key) {
      try { how[key] = localStorage.getItem(STORED[key]) !== 'off'; } catch (e) { how[key] = true; }
    });
    return how;
  }

  window.songChords = {
    get: stored,
    set: function (how) {
      Object.keys(STORED).forEach(function (key) {
        try { localStorage.setItem(STORED[key], how[key] ? 'on' : 'off'); } catch (e) {}
      });
      lay(how);
    }
  };
  // At once, the deck being parsed: before the slides are fitted, so a line
  // is fitted as it will stay
  lay(stored());

  window.addEventListener('load', function () {
    // The outer element handles fixed positioning in plain (unzoomed) viewport
    // pixels; the inner one gets the CSS `zoom` applied. Zooming the outer
    // element directly would also scale its own left/top offsets, throwing
    // off the positioning math below.
    // Not read out as it appears: the focus goes into it, to its ✕, and a
    // screen reader goes through it at its listener's pace, a string at a
    // time, to the OK at its end. Read out whole, the tab was a jumble with
    // no way back to a string. ✕ and OK are a screen reader's and the
    // keyboard's, unseen until focused (shared.css): a finger closes it by a
    // tap beside it, as before.
    var tooltip = el('div');
    tooltip.id = 'chord-tooltip';
    tooltip.setAttribute('role', 'dialog');
    var closeButton = el('button', 'chord-tooltip-close', '✕');
    closeButton.type = 'button';
    closeButton.setAttribute('aria-label', 'Schliessen');
    var tooltipInner = el('div', 'chord-tooltip-inner');
    var okButton = el('button', 'chord-tooltip-ok', 'OK');
    okButton.type = 'button';
    tooltip.append(closeButton, tooltipInner, okButton);
    document.body.appendChild(tooltip);
    document.body.classList.add('chords-clickable');

    var MARGIN = 12;
    var activeChord = null;

    // Each chord is a real <button> (chord_buttons in lib/build_helpers.rb):
    // Tab reaches it, Enter and Space press it, natively. Space is also
    // Reveal's page turn: keyboardCondition in body-controls.html leaves it to
    // a chord focused from the keyboard, and after a mouse click blurs the
    // chord and turns the page instead.
    var CHORD = '.reveal section button.chord';
    Array.prototype.forEach.call(document.querySelectorAll(CHORD), opensTooltip);

    function hideTooltip() {
      // Back to the chord, if the focus was in here (not where a tap beside
      // it put it, nor on a heading the deck has moved to: screen-reader.js)
      if (activeChord && tooltip.contains(document.activeElement)) activeChord.focus({ preventScroll: true });
      tooltip.classList.remove('visible');
      if (activeChord) {
        activeChord.classList.remove('chord-active');
        activeChord.setAttribute('aria-expanded', 'false');
      }
      activeChord = null;
    }

    // Mobile Safari's address/tab bar means `window.innerWidth/innerHeight`
    // (the layout viewport) can be bigger than what's actually visible on
    // screen (the visual viewport) — `getBoundingClientRect()` coordinates
    // are layout-viewport-relative, same as our `position: fixed` tooltip,
    // so no offset translation is needed there, but clamping against
    // `window.innerHeight` alone can place the tooltip in a region that's
    // technically in the DOM layout but currently hidden behind Safari's
    // chrome. `visualViewport` reports the truly-visible area.
    function viewportSize() {
      var vv = window.visualViewport;
      return vv ? { width: vv.width, height: vv.height } : { width: window.innerWidth, height: window.innerHeight };
    }

    function positionTooltip(anchor) {
      var rect = anchor.getBoundingClientRect();
      var vp = viewportSize();
      var tw = tooltip.offsetWidth;
      var th = tooltip.offsetHeight;

      var left = rect.left;
      if (left + tw > vp.width - MARGIN) left = vp.width - tw - MARGIN;
      if (left < MARGIN) left = MARGIN;

      var top = rect.bottom + MARGIN;
      if (top + th > vp.height - MARGIN) top = rect.top - th - MARGIN;
      if (top < MARGIN) top = MARGIN;

      tooltip.style.left = left + 'px';
      tooltip.style.top = top + 'px';
    }

    // Start from the chord's size as it appears on screen: its computed font
    // size times the slide's auto-fit scale (see slide-zoom.js — a transform,
    // so getComputedStyle doesn't include it; the rendered box over the
    // layout box does). That scale is calibrated to fill the screen with THAT
    // slide's content — on a sparse slide (few lines, small viewport) it can
    // be huge. Matching it 1:1 is a good
    // starting point but can make the (much longer, ~18-character-wide) tab
    // text overflow, especially on a narrow phone. Shrink it back down to a
    // fraction of the viewport — not just barely-fits-full-screen — so it
    // reads as a compact tooltip next to the chord rather than a full-screen
    // panel, and so there's still room to position it near the chord.
    function fitFontSize(chordEl) {
      var slideScale = chordEl.offsetHeight ? chordEl.getBoundingClientRect().height / chordEl.offsetHeight : 1;
      var desired = parseFloat(getComputedStyle(chordEl).fontSize) * slideScale;
      // A chord in the slide's preview of its next line is set smaller than
      // the lyrics (shared.css); its fingering reads at the lyrics' size all
      // the same, as large as the next slide's own chord will show it.
      var preview = chordEl.closest('.next-line');
      if (preview) desired *= parseFloat(getComputedStyle(preview.parentElement).fontSize) / parseFloat(getComputedStyle(preview).fontSize);
      tooltipInner.style.fontSize = desired + 'px';

      var vp = viewportSize();
      var maxW = vp.width * 0.7 - MARGIN * 2;
      var maxH = vp.height * 0.45 - MARGIN * 2;
      var scale = Math.min(1, maxW / tooltip.offsetWidth, maxH / tooltip.offsetHeight);
      if (scale < 1) tooltipInner.style.fontSize = (desired * scale) + 'px';
    }

    function showTooltip(chordEl) {
      var chordName = chordEl.textContent.trim();
      var songSection = chordEl.closest('section');
      songSection = songSection ? songSection.parentElement : null;

      tooltipInner.innerHTML = '';
      tooltipInner.appendChild(buildTooltipContent(chordName, lookupChord(chordName, songSection)));

      tooltip.setAttribute('aria-label', 'Details zu Akkord ' + (chordEl.getAttribute('aria-label') || chordName));
      tooltip.classList.add('visible');
      fitFontSize(chordEl);
      positionTooltip(chordEl);
      closeButton.focus({ preventScroll: true });
    }
    closeButton.addEventListener('click', hideTooltip);
    okButton.addEventListener('click', hideTooltip);

    document.addEventListener('click', function (e) {
      var chordEl = e.target.closest && e.target.closest(CHORD);
      if (chordEl) {
        e.preventDefault();
        e.stopPropagation();
        if (activeChord === chordEl) { hideTooltip(); return; }
        if (activeChord) {
          activeChord.classList.remove('chord-active');
          activeChord.setAttribute('aria-expanded', 'false');
        }
        activeChord = chordEl;
        chordEl.classList.add('chord-active');
        chordEl.setAttribute('aria-expanded', 'true');
        showTooltip(chordEl);
        return;
      }
      if (!tooltip.contains(e.target)) hideTooltip();
    });

    // Capture phase: intercept Escape before Reveal's own document-level
    // handler sees it (it uses Escape to toggle overview mode).
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && tooltip.classList.contains('visible')) {
        e.stopPropagation();
        e.preventDefault();
        hideTooltip();
      }
    }, true);

    if (window.Reveal) Reveal.on('slidechanged', hideTooltip);

    // Close on any viewport change (orientation flip, Safari's toolbar
    // show/hide, browser resize) rather than trying to reposition/rescale a
    // stale tooltip — its position and font size were computed for the old
    // viewport and slide-zoom.js will itself recompute the slide's scale.
    window.addEventListener('resize', hideTooltip);
    window.addEventListener('orientationchange', hideTooltip);
    if (window.visualViewport) window.visualViewport.addEventListener('resize', hideTooltip);
  });
})();
