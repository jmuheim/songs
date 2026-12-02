// The ⭐ on each song, a device's playlist, and in a session the ❤️, a
// guest's wish to sing it. The build (wish_button in lib/build_helpers.rb)
// puts one button.song-wish in the song's row of the table of contents and
// one on its title slide, both with the song's slug as data-song; this wires
// them. It owns what shows — the mark's fill (aria-pressed: this device
// wishes the song, or has it on its playlist), the count of devices in the
// session that wish it — and nothing of the room: body-controls.html keeps
// this device's playlist and wishes, carries them over multiplex and tallies
// everyone's, and drives this through window.songWishes. A playlist shows a
// ⭐ instead of the ❤️, and each song's place on it (ranks) rather than a
// count: another shape, not just another colour, which not everyone tells
// apart. Outside a session there is no room to count, and every device's
// marks are its own playlist. The songs played this evening wear a ✓, and a
// guest's hearts are only to read while the host alone makes the playlist.
// See decisions/2026-11-11-guests-wish-for-songs-with-a-heart-counted-per-session.md,
// decisions/2026-11-26-the-hosts-playlist-and-the-next-song-button.md and
// decisions/2026-12-01-every-device-has-a-playlist-of-its-own.md.
(function () {
  function init() {
    var buttons = Array.prototype.slice.call(document.querySelectorAll('button.song-wish'));
    if (!buttons.length) return;

    var label = buttons[0].querySelector('.visually-hidden').textContent;
    var heart = buttons[0].querySelector('.song-wish-heart use').getAttribute('href');
    var PLAYLIST_LABEL = 'Auf die Playlist';
    var PLAYLIST_SYMBOL = '#icon-star'; // the sprite's (style/icons/icons.svg)
    // „Lied wünschen: Imagine": a screen reader that lands on a mark by itself
    // (by swiping, from the rotor) hears which song it is for. The title is
    // the song's title slide's, without the artist (split_song_artist).
    function titleOf(slug) {
      var slide = document.getElementById(slug);
      var title = slide && slide.querySelector('h1');
      return title ? title.textContent.replace(/\s+/g, ' ').trim() : '';
    }
    // The title as a text of its own, in the song's language (`lang`,
    // inject_song_languages in build_helpers.rb), for a screen reader's voice
    // in a line of German
    function titleIn(slug) {
      var slide = document.getElementById(slug);
      var title = slide && slide.querySelector('h1');
      var span = document.createElement('span');
      span.textContent = titleOf(slug);
      if (title && title.lang) span.lang = title.lang;
      return span;
    }
    function titled(text, slug) {
      return titleOf(slug) ? [text + ': ', titleIn(slug)] : [text];
    }
    function wishes(count) {
      return count === 1 ? '1 Wunsch' : count + ' Wünsche';
    }
    var onToggle = null;
    var mine = {};    // slug → true: this device's wishes (or the playlist's songs)
    var counts = {};  // slug → devices in the session wishing the song
    var ranks = null; // slug → place on the playlist, instead of the counts
    var played = {};  // slug → true: played this evening
    var enabled = true;

    // Only what changed: a slide's size is watched (slide-zoom.js), and the
    // tally comes in every few seconds
    function setText(el, text) {
      if (el.textContent !== text) el.textContent = text;
    }
    // A label of parts, texts and a title (titleIn), likewise
    function setParts(el, parts) {
      var text = parts.map(function (part) { return part.textContent === undefined ? part : part.textContent; }).join('');
      if (el.textContent !== text) el.replaceChildren.apply(el, parts);
    }
    function setSymbol(button, symbol) {
      var use = button.querySelector('.song-wish-heart use');
      if (use.getAttribute('href') !== symbol) use.setAttribute('href', symbol);
    }

    function render() {
      buttons.forEach(function (button) {
        var slug = button.getAttribute('data-song');
        var wished = !!mine[slug];
        var parts;
        button.setAttribute('aria-pressed', wished ? 'true' : 'false');
        button.disabled = !enabled;
        button.classList.toggle('song-played', !!played[slug]);
        setSymbol(button, ranks ? PLAYLIST_SYMBOL : heart);
        if (ranks) {
          var rank = ranks[slug];
          setText(button.querySelector('.song-wish-count'), rank ? rank + '.' : '');
          parts = titled(PLAYLIST_LABEL, slug).concat(rank ? ', Platz ' + rank : []);
        } else {
          var count = counts[slug] || 0;
          setText(button.querySelector('.song-wish-count'), count ? String(count) : '');
          parts = titled(label, slug).concat(', ' + wishes(count));
        }
        setParts(button.querySelector('.visually-hidden'), parts.concat(played[slug] ? ', gespielt' : []));
      });
    }

    buttons.forEach(function (button) {
      button.addEventListener('click', function () {
        if (onToggle) onToggle(button.getAttribute('data-song'));
      });
    });

    window.songWishes = {
      // Called with the song's slug when a heart is pressed; body-controls.html
      // toggles the wish and calls show back
      onToggle: function (fn) { onToggle = fn; },
      // What the hearts show: which are pressed (mine: this device's wishes,
      // or the playlist's songs), the room's tally (counts, slug → devices),
      // a playlist's places instead (ranks, slug → 1, 2, …; null for the
      // counts), the songs played this evening (played, as slugs) and
      // whether they take a press (enabled: not a guest's while the host
      // alone makes the playlist). All at once, so they render once.
      show: function (state) {
        mine = {};
        (state.mine || []).forEach(function (slug) { mine[slug] = true; });
        counts = state.counts || {};
        ranks = state.ranks || null;
        played = {};
        (state.played || []).forEach(function (slug) { played[slug] = true; });
        enabled = state.enabled !== false;
        render();
      },
      // What a press of a mark did, in words, for a toast: a screen reader
      // doesn't read out the button's label as it changes, the count with it.
      // Its parts, the song's title in its language (titleIn) among them
      said: function (slug) {
        var title = titleIn(slug);
        if (ranks) {
          return mine[slug] ? [title, ' auf der Playlist' + (ranks[slug] ? ', Platz ' + ranks[slug] : '')]
                            : [title, ' von der Playlist genommen'];
        }
        var count = wishes(counts[slug] || 0);
        return mine[slug] ? [title, ' gewünscht, ' + count]
                          : ['Wunsch für ', title, ' zurückgenommen, ' + count];
      }
    };

    render();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
