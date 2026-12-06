require 'capybara/rspec'

RSpec.describe 'mobile layout', :js, type: :feature do
  before(:all) do
    FixtureBuilder.build!
    FileServer.start
    MultiplexServer.start
    Capybara.app_host = FileServer.url
  end

  def load_presentation
    visit FixtureBuilder::URL_PATH
    wait_for_reveal
  end

  # --- @media (max-width: 768px) { section#TOC { font-size: 0.75em } }, and
  # the filter bar and the toast on a phone held upright ---

  describe '#TOC font-size media query' do
    it 'is 0.75em on mobile, inherits on desktop, and is smaller on mobile than desktop; on a phone the filter bar keeps clear of the top corners and a toast of the bottom ones' do
      page.driver.browser.resize(width: 375, height: 812)
      load_presentation
      mobile_px = page.evaluate_script(
        "parseFloat(getComputedStyle(document.querySelector('section#TOC')).fontSize)"
      )
      parent_px = page.evaluate_script(
        "parseFloat(getComputedStyle(document.querySelector('section#TOC').parentElement).fontSize)"
      )
      expect(mobile_px).to be_within(0.5).of(parent_px * 0.75)

      # The filter bar starts below the top corners (📖, and the footsteps
      # of the guest who keeps the scrolling, shown here), which left
      # too little room between them for its selects: none of its controls
      # lies under one. Its labels are hidden there, and still name their
      # selects
      page.execute_script("Reveal.slide(1); document.getElementById('scroll-resign').hidden = false")
      expect(page).to have_css('section#TOC.present')
      corners = %w[go-to-toc scroll-resign]
      overlapping = page.evaluate_script(<<~JS)
        (function () {
          function hit(a, b) { return a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom; }
          var corners = #{corners.to_json}.map(function (id) { return document.getElementById(id).getBoundingClientRect(); });
          return Array.prototype.filter.call(document.querySelectorAll('#toc-filter select, #toc-filter button'), function (control) {
            var r = control.getBoundingClientRect();
            return corners.some(function (c) { return hit(r, c); });
          }).map(function (control) { return control.textContent.trim().slice(0, 20); });
        })()
      JS
      expect(page.evaluate_script("document.querySelectorAll('#toc-filter select, #toc-filter button').length")).to be >= 4 # else this proves little
      expect(overlapping).to eq([])
      labels = page.evaluate_script(<<~JS)
        Array.prototype.map.call(document.querySelectorAll('#toc-filter select'), function (select) {
          return [select.labels[0].textContent.trim(), select.labels[0].getBoundingClientRect().width];
        })
      JS
      expect(labels.map(&:first)).to eq(%w[Sprache Genre])
      expect(labels.map(&:last)).to all(be <= 1)
      # „Lieder von" and „Zurücksetzen" share their row, „Zurücksetzen" with
      # its count of songs too: the fixture's 5 set to as many digits as the
      # book's. Not on the CI runner: the pills are set in the platform's own
      # sans-serif, Helvetica on an iPhone and on a Mac, and the Linux
      # runner's, which no phone reads the book in, is another width
      unless ENV['CI']
        page.execute_script("document.querySelector('#toc-filter-reset .toc-filter-count').textContent = '88'")
        tops = page.evaluate_script("['toc-filter-gastgeber-open', 'toc-filter-reset'].map(function (id) { return document.getElementById(id).getBoundingClientRect().top; })")
        expect(tops.first).to eq(tops.last)
      end

      # A toast is a pill between 🔥 and ⚙️, clear of both, and they stay
      # where they are
      bottoms = page.evaluate_script("['multiplex-status-button', 'open-settings'].map(function (id) { return document.getElementById(id).getBoundingClientRect().bottom; })")
      find('#toc-filter select', match: :first).select('Englisch')
      expect(page).to have_css('#multiplex-toast.visible', text: 'Lieder gefunden')
      clear = page.evaluate_script(<<~JS)
        (function () {
          var toast = document.getElementById('multiplex-toast').getBoundingClientRect();
          return ['multiplex-status-button', 'open-settings'].every(function (id) {
            var corner = document.getElementById(id).getBoundingClientRect();
            return toast.right <= corner.left || corner.right <= toast.left;
          });
        })()
      JS
      expect(clear).to be true
      # …and takes no tap: what lies under it („Nächstes Lied" at a song's
      # end) gets it
      in_toast = page.evaluate_script(<<~JS)
        (function (r) { return !!document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2).closest('#multiplex-toast'); })(
          document.getElementById('multiplex-toast').getBoundingClientRect())
      JS
      expect(in_toast).to be false
      expect(page.evaluate_script("['multiplex-status-button', 'open-settings'].map(function (id) { return document.getElementById(id).getBoundingClientRect().bottom; })")).to eq(bottoms)
      # Ringed in the background's colour, or it merged with a title in the
      # links' colour behind it
      ring, background = page.evaluate_script(<<~JS)
        (function (style) { return [style.borderTopWidth + ' ' + style.borderTopStyle + ' ' + style.borderTopColor, getComputedStyle(document.body).backgroundColor]; })(
          getComputedStyle(document.getElementById('multiplex-toast')))
      JS
      expect(ring).to eq("2px solid #{background}")

      page.driver.browser.resize(width: 1280, height: 800)
      load_presentation
      desktop_px = page.evaluate_script(
        "parseFloat(getComputedStyle(document.querySelector('section#TOC')).fontSize)"
      )
      parent_px = page.evaluate_script(
        "parseFloat(getComputedStyle(document.querySelector('section#TOC').parentElement).fontSize)"
      )
      expect(desktop_px).to be_within(0.5).of(parent_px)
      expect(mobile_px).to be < desktop_px
    end
  end

  # --- @media (width < 500px), (height < 500px) { .modal-box { font-size: 1.35rem } } ---

  describe 'dialogs on a phone held sideways' do
    it 'fit every dialog on the screen, the settings with their fonts included, upright and on a laptop as well' do
      # An iPhone 13 held sideways, Safari's bars shown; an iPhone SE held
      # upright, likewise; a laptop's browser window, its own bars taken off
      [[844, 390], [375, 667], [1280, 680]].each do |width, height|
        page.driver.browser.resize(width: width, height: height)
        load_presentation
        # Each dialog opened straight from script: through its own button,
        # half of them need a session, a host and a song first. All that
        # matters here is their size once open, the 🔥 dialog's both as a
        # visitor and as a host sees it. With a background picture, its
        # dialog shows the veil and whether it moves too. The playlist with
        # every song on it, put in its list by its own button
        page.execute_script(<<~JS)
          document.querySelectorAll('#TOC button.song-wish[aria-pressed="false"]').forEach(function (star) { star.click(); });
          document.getElementById('open-playlist').click();
          document.getElementById('playlist-modal').close();
        JS
        expect(page).to have_css('#playlist-list li', minimum: 5, visible: :all)
        [false, true].each do |picture|
          overflowing = page.evaluate_script(<<~JS)
            (function () {
              document.body.classList.toggle('custom-background', #{picture});
              // Nor wider: a box wider than the dialog lost its right edge
              function tooTall(dialog) {
                dialog.showModal();
                var overflows = dialog.scrollHeight > dialog.clientHeight || dialog.scrollWidth > dialog.clientWidth;
                dialog.close();
                return overflows;
              }
              var overflowing = Array.prototype.filter.call(document.querySelectorAll('dialog.overlay-modal'), tooTall)
                .map(function (dialog) { return dialog.id; });
              // The 🔥 dialog as the host sees it, the most it offers: 🚀
              // with its hint, „Gäste dürfen Lieder wünschen", 🔗 and 🏁,
              // none of a visitor's
              var shown = ['live-toggle', 'live-toggle-hint', 'wish-mode-label', 'show-qr', 'session-end'];
              var gone = ['multiplex-info-join', 'session-join', 'host-login'];
              shown.concat(gone).forEach(function (id) { document.getElementById(id).hidden = gone.indexOf(id) >= 0; });
              if (tooTall(document.getElementById('multiplex-info-modal'))) overflowing.push('multiplex-info-modal as host');
              shown.concat(gone).forEach(function (id) { document.getElementById(id).hidden = shown.indexOf(id) >= 0; });
              // The playlist's in a session, as its host sees it: the line
              // on whose playlist counts, and what was just done
              var session = document.getElementById('playlist-session-info'), status = document.getElementById('playlist-status');
              session.hidden = false;
              status.textContent = 'Zufällig geordnet';
              if (tooTall(document.getElementById('playlist-modal'))) overflowing.push('playlist-modal in a session');
              session.hidden = true;
              status.textContent = '';
              return overflowing;
            })()
          JS
          expect(page.evaluate_script("document.querySelectorAll('dialog.overlay-modal').length")).to be >= 7 # else this proves little
          expect(overflowing).to eq([]), "at #{width}×#{height}#{' with a picture' if picture}: #{overflowing.join(', ')}"
        end
        # The playlist's rows are a song to a line, on a phone held upright
        # too, where its buttons leave a title little room: one too long
        # ends in „…", it doesn't wrap
        lines, cut = page.evaluate_script(<<~JS)
          (function () {
            var dialog = document.getElementById('playlist-modal');
            dialog.showModal();
            var songs = Array.prototype.slice.call(dialog.querySelectorAll('.playlist-song'));
            var lines = songs.map(function (song) {
              var range = document.createRange();
              range.selectNodeContents(song);
              var tops = Array.prototype.map.call(range.getClientRects(), function (rect) { return Math.round(rect.top); });
              return new Set(tops).size;
            });
            var cut = songs.some(function (song) { return song.scrollWidth > song.clientWidth; });
            dialog.close();
            return [lines, cut];
          })()
        JS
        expect(lines).to all(eq(1)), "at #{width}×#{height}: #{lines.inspect}"
        expect(cut).to be(true) if width == 375 # else this proves little
      end
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end
  end

  # --- @media (pointer: coarse), (width < 500px) { .reveal .controls { opacity: 0 } } ---

  describe 'navigation chevrons' do
    it 'keeps them on a touch screen for a screen reader alone: invisible, out of a finger\'s way, and no room taken from the slide' do
      # Touch emulation is what makes Chrome report a coarse primary pointer;
      # CDP's setEmulatedMedia cannot set the pointer feature.
      page.driver.browser.page.command('Emulation.setTouchEmulationEnabled', enabled: true, maxTouchPoints: 5)
      load_presentation
      expect(page.evaluate_script("matchMedia('(pointer: coarse)').matches")).to be true # else this proves nothing

      # A swipe pages the deck, so nobody sees them. But with VoiceOver or
      # TalkBack on, the swipes are the screen reader's, and the chevrons the
      # only way to page: they stay in the page (screen_reader_spec.rb)
      expect(page).to have_css('.reveal .controls', visible: :hidden)
      display, opacity, pointer_events = page.evaluate_script(<<~JS)
        (function () {
          var controls = document.querySelector('.reveal .controls');
          return [getComputedStyle(controls).display, getComputedStyle(controls).opacity,
                  getComputedStyle(controls.querySelector('.navigate-right')).pointerEvents];
        })()
      JS
      expect(display).not_to eq('none')
      expect(opacity).to eq('0')
      expect(pointer_events).to eq('none')

      # Unseen, they take no tap: one where › is goes to the slide under it
      expect(page).to have_css('.reveal .controls .navigate-right.enabled', visible: :all) # else it had nowhere to go anyway
      x, y = page.evaluate_script(<<~JS)
        (function (r) { return [r.left + r.width / 2, r.top + r.height / 2]; })(
          document.querySelector('.reveal .controls .navigate-right').getBoundingClientRect())
      JS
      page.driver.browser.mouse.click(x: x, y: y)
      expect(slide_indices).to eq([0, 0])

      # And the slide is fitted to the whole screen, not between them: a
      # slide of lyrics (its box is its widest line) reaches two of its edges
      page.execute_script("Reveal.slide(2, 2)") # Grundakkorde
      expect(page).to have_css('section.present.level2 > .slide-content[data-fitted]')
      filled = page.evaluate_script(<<~JS)
        (function (r) { return Math.max(r.width / innerWidth, r.height / innerHeight); })(
          Reveal.getCurrentSlide().querySelector('.slide-content').getBoundingClientRect())
      JS
      expect(filled).to be_within(0.01).of(1)
    end
  end

  # --- the corner buttons' tooltips: the links' colour, sized to the screen ---

  describe 'tooltips of the corner buttons' do
    let(:tooltips) do
      %w[go-to-toc scroll-resign multiplex-status-button open-settings].map do |id|
        "document.querySelector('##{id} > .visually-hidden')"
      end
    end

    it 'are a solid pill in the links\' colour with the background\'s colour for the text, no border' do
      page.driver.browser.resize(width: 1280, height: 800)
      load_presentation
      colours = page.evaluate_script(<<~JS)
        (function () {
          // All four at once, as on the first visit (the intro): a tooltip
          // otherwise shows under the mouse or the keyboard's focus only
          document.body.classList.add('controls-intro');
          document.body.classList.remove('controls-idle');
          var button = document.getElementById('open-settings');
          var tip = button.querySelector('.visually-hidden');
          var b = getComputedStyle(button), t = getComputedStyle(tip);
          return { buttonColor: b.color, buttonBackground: b.backgroundColor,
                   tipColor: t.color, tipBackground: t.backgroundColor,
                   border: t.borderTopWidth + ' ' + t.borderBottomWidth };
        })()
      JS
      aggregate_failures do
        # The icon is in the links' colour on the page's background: the pill
        # is the same two the other way round, like the filled buttons
        expect(colours['tipBackground']).to eq(colours['buttonColor'])
        expect(colours['tipColor']).to eq(colours['buttonBackground'])
        # A transparent border used to bridge the gap to the button, and
        # squared off the corners beside it
        expect(colours['border']).to eq('0px 0px')
      end
    end

    it 'take the font size the width and the height leave, and two side by side never overlap' do
      # A laptop; an iPhone upright and an iPhone SE upright (two tooltips of
      # a row would overlap at a fixed size); an iPhone held sideways (they
      # would cover the slide)
      { [1280, 800] => 32, [375, 812] => 18.75, [320, 568] => 16, [844, 390] => 19.5 }.each do |(width, height), size|
        page.driver.browser.resize(width: width, height: height)
        load_presentation
        measured = page.evaluate_script(<<~JS)
          (function () {
            document.body.classList.add('controls-intro');
            document.body.classList.remove('controls-idle');
            document.getElementById('scroll-resign').hidden = false; // the guest's who keeps the scrolling
            var tips = [#{tooltips.join(', ')}];
            var rects = tips.map(function (tip) { return tip.getBoundingClientRect(); });
            return { size: parseFloat(getComputedStyle(tips[0]).fontSize),
                     // top row: 📖 and the footsteps; bottom row: 🔥 and ⚙️
                     topGap: rects[1].left - rects[0].right,
                     bottomGap: rects[3].left - rects[2].right };
          })()
        JS
        expect(measured['size']).to be_within(0.1).of(size), "font size at #{width}x#{height}"
        expect(measured['topGap']).to be > 0, "top row at #{width}x#{height}"
        expect(measured['bottomGap']).to be > 0, "bottom row at #{width}x#{height}"
      end
    end
  end

  # --- section#TOC overflow / scroll behaviour ---

  describe '#TOC scroll behaviour' do
    it 'has overflow-y: scroll and fills the full viewport height' do
      page.driver.browser.resize(width: 1280, height: 800)
      load_presentation
      overflow = page.evaluate_script(
        "getComputedStyle(document.querySelector('section#TOC')).overflowY"
      )
      expect(overflow).to eq('scroll')

      height_style = page.evaluate_script(
        "document.querySelector('section#TOC').style.height || getComputedStyle(document.querySelector('section#TOC')).height"
      )
      expect(height_style.to_f).to be > 0
    end

    # Under ⚙️ (and 🔥) the last songs' ⭐ took no tap: scrolled to its end,
    # the list leaves them room. The fixture's five songs fit any screen, so
    # the list is made as long as the book's, by copies of its rows
    it 'scrolls the last song clear of the bottom corners' do
      [[1280, 800], [375, 667]].each do |width, height|
        page.driver.browser.resize(width: width, height: height)
        load_presentation
        page.execute_script('Reveal.slide(1)')
        expect(page).to have_css('section#TOC.present')
        hits = page.evaluate_script(<<~JS)
          (function () {
            var toc = document.getElementById('TOC'), list = toc.querySelector('ol');
            var rows = Array.prototype.slice.call(list.children);
            for (var i = 0; i < 16; i++) rows.forEach(function (row) { list.appendChild(row.cloneNode(true)); });
            toc.scrollTop = toc.scrollHeight;
            if (toc.scrollTop === 0) return 'no scroll'; // else this proves nothing
            var stars = toc.querySelectorAll('ol li button.song-wish');
            var star = stars[stars.length - 1].getBoundingClientRect();
            var corners = ['multiplex-status-button', 'open-settings'].map(function (id) { return document.getElementById(id).getBoundingClientRect(); });
            return {
              tapped: !!document.elementFromPoint(star.right - 8, star.top + star.height / 2).closest('button.song-wish'),
              clear: corners.every(function (c) { return star.bottom <= c.top; })
            };
          })()
        JS
        expect(hits).to eq('tapped' => true, 'clear' => true), "at #{width}×#{height}"
      end
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end
  end
end
