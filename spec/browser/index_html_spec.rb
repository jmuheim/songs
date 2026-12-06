require 'capybara/rspec'
require 'digest'

RSpec.describe 'index.html', :js, type: :feature do
  # The slides slide-zoom.js fits (its FITTED): every one but the TOC
  FITTED_CONTENT = 'section.deck-title-slide > .slide-content, section.level1 > .slide-content, section.level2 > .slide-content'.freeze

  before(:all) do
    FixtureBuilder.build!
    FileServer.start
    MultiplexServer.start
    Capybara.app_host = FileServer.url
  end

  # Standard setup shared by most groups
  def load_presentation
    visit FixtureBuilder::URL_PATH
    wait_for_reveal
  end

  # ⚙️'s menu, and the screen +name+ in it („Farben", „Schriften", …). One
  # open already closes first, from script: it is not what is tested here
  def settings_screen(name)
    page.execute_script("document.querySelectorAll('dialog.settings-screen[open]').forEach(function (d) { d.close(); })")
    click_button('Einstellungen')
    within('#settings-modal') { click_button(name) }
    expect(page).to have_css('dialog.settings-screen[open]')
  end

  def go_to_first_song
    # v=0 is the song's title slide; the first slide that carries chords is
    # v=1 (its „Infos über das Lied" are a dialog, inject_song_infos).
    page.evaluate_script("Reveal.slide(3, 1)")
    wait_for_js("Reveal.getIndices().h === 3 && Reveal.getIndices().v === 1")
  end

  # The address a QR code carries. Neither its picture's alt text nor a title
  # says it (read out, the session's secret was a jumble of letters), so
  # qrcodejs is wrapped to note what it is given
  def capture_qr_address
    page.execute_script(<<~JS)
      var real = QRCode;
      window.QRCode = function (el, options) { window.qrAddress = options.text; return new real(el, options); };
      Object.assign(window.QRCode, real);
      window.QRCode.prototype = real.prototype;
    JS
  end

  def qr_address = page.evaluate_script('window.qrAddress')

  def backdrop_click(id)
    page.execute_script("document.getElementById('#{id}').click()") # e.target must be the overlay, not a child
  end

  # open_live_scroll_dialog, session_secret, join_session, log_in_as_host,
  # press_live and start_live: spec/support/session_helpers.rb

  # A second socket (forceNew, so the relay sees it as another client) in this
  # tab's session that learns the live scroll's id from the host's own
  # heartbeat and then, on demand, volunteers under an id no real tab owns. The
  # named scroller therefore never sends any state — exactly the live moment
  # just after a guest takes over, its first state still crossing the network.
  # Real localhost tabs can't reproduce it: their state arrives in
  # milliseconds, before the release checker's next tick.
  def install_phantom_guest
    page.execute_script(<<~JS)
      window._phantom = { connected: false, liveId: null };
      var cfg = window.MULTIPLEX;
      var spy = io(cfg.url, { forceNew: true });
      spy.on('connect', function() { window._phantom.connected = true; });
      spy.on(cfg.socketId, function(data) {
        if (data && data.type === 'host' && data.live && data.live.mode === 'guest' && !data.live.scrollerId) {
          window._phantom.liveId = data.live.id;
        }
      });
      window._phantomVolunteer = function() {
        spy.emit('multiplex-statechanged', {
          type: 'volunteer', liveId: window._phantom.liveId, from: 'phantom-guest',
          secret: cfg.secret, socketId: cfg.socketId
        });
      };
      // Simulates the phantom guest resuming after a silence — a state
      // message is all it takes to refresh lastLiveAt on the receiving end.
      window._phantomState = function() {
        spy.emit('multiplex-statechanged', {
          type: 'state', liveId: window._phantom.liveId, state: { indexh: 4, indexv: 0 },
          from: 'phantom-guest', secret: cfg.secret, socketId: cfg.socketId
        });
      };
    JS
  end

  # A second socket (forceNew) in this tab's session that feeds it fabricated
  # `host` broadcasts, standing in for a host. Driving a real two-guest race
  # to test the *losing* side's feedback doesn't work: the relay resolves it in
  # milliseconds, well before a second real tab could still have its invite
  # open to lose from (see install_phantom_guest above for the same problem
  # from the host's side).
  def install_spy
    page.execute_script("window._spy = io(window.MULTIPLEX.url, { forceNew: true });")
    wait_for_js("window._spy.connected")
    expect(page.evaluate_script("window._spy.connected")).to be true
  end

  def spy_send_host(live, claim: 1, fresh: false)
    page.execute_script(<<~JS)
      window._spy.emit('multiplex-statechanged', Object.assign({
        type: 'host', claim: #{claim}, fresh: #{fresh}, live: #{live.to_json}
      }, { secret: window.MULTIPLEX.secret, socketId: window.MULTIPLEX.socketId, from: 'spy' }));
    JS
  end

  def tooltip_shown?(id)
    page.evaluate_script("getComputedStyle(document.querySelector('##{id} > .visually-hidden')).clipPath") == 'none'
  end

  # The titles in the table of contents that its filter leaves standing
  def toc_entries
    page.evaluate_script(<<~'JS')
      Array.prototype.map.call(document.querySelectorAll('#TOC nav li:not(.toc-hidden) a'),
        function(a) { return a.textContent.replace(/\s+/g, ' ').trim(); })
    JS
  end

  # Simulate a touch swipe by (dx, dy) px across the current slide. Below
  # Capybara on purpose: a swipe has no Capybara action, and Cuprite's mouse
  # emits pointerType 'mouse', which both Reveal and the song-book's swipe guard
  # ignore. We drive the very events they listen to — pointer events with
  # pointerType 'touch' where the browser has them (Chrome does), touch events
  # otherwise. Each swipe is a new finger with a pointerId of its own, as on a
  # real touch screen: Reveal keeps every finger down in a map by that id, and
  # with one id for all, a finger it never heard come up was overwritten by
  # the next instead of lingering as a second one.
  def swipe(dx:, dy:)
    page.execute_script(<<~JS, dx, dy)
      var dx = arguments[0], dy = arguments[1];
      var usePointer = ('onpointerdown' in window);
      var el = Reveal.getCurrentSlide();
      var r = el.getBoundingClientRect();
      var x0 = Math.round(r.left + r.width / 2), y0 = Math.round(r.top + r.height / 2);
      var id = window.swipePointerId = (window.swipePointerId || 1) + 1;
      function fire(type, x, y) {
        el.dispatchEvent(new PointerEvent(type, { pointerId: id, pointerType: 'touch',
          clientX: Math.round(x), clientY: Math.round(y), bubbles: true, cancelable: true }));
      }
      if (!usePointer) throw new Error('swipe helper assumes pointer events');
      fire('pointerdown', x0, y0);
      for (var i = 1; i <= 5; i++) fire('pointermove', x0 + dx * i / 5, y0 + dy * i / 5);
      fire('pointerup', x0 + dx, y0 + dy);
    JS
  end

  def center_of(selector)
    page.evaluate_script(<<~JS)
      (function(r) { return [r.left + r.width / 2, r.top + r.height / 2]; })(document.querySelector(#{selector.to_json}).getBoundingClientRect())
    JS
  end

  # A finger dragged +dy+ px down (negative: up) from the middle of +selector+.
  # Unlike `swipe`, real touches through Chrome's input pipeline (CDP), for
  # what the browser itself does with them: scroll the page, hit-test, click.
  def finger_swipe(selector, dy)
    x, y = center_of(selector)
    cdp = page.driver.browser.page
    cdp.command('Input.dispatchTouchEvent', type: 'touchStart', touchPoints: [{ x: x, y: y }])
    (1..10).each { |i| cdp.command('Input.dispatchTouchEvent', type: 'touchMove', touchPoints: [{ x: x, y: y + dy * i / 10.0 }]) }
    cdp.command('Input.dispatchTouchEvent', type: 'touchEnd', touchPoints: [])
  end

  # A finger's tap at (+x+, +y+), the same way
  def finger_tap(x, y)
    cdp = page.driver.browser.page
    cdp.command('Input.dispatchTouchEvent', type: 'touchStart', touchPoints: [{ x: x, y: y }])
    cdp.command('Input.dispatchTouchEvent', type: 'touchEnd', touchPoints: [])
  end

  # -----------------------------------------------------------------------
  # Structure & initial state
  # -----------------------------------------------------------------------
  describe 'structure' do
    before { load_presentation }

    it 'has the correct DOM structure and initial state' do
      expect(page).to have_css('section.deck-title-slide.present')
      expect(page.evaluate_script("document.documentElement.lang")).to eq('de-CH')
      # Three corners, a control each: Vollbild went into ⚙️'s menu, with
      # every other thing to set, a screen each
      expect(page).to have_css('.controls-group .ctrl', count: 3)
      within('#top-left-controls') { expect(page).to have_link('Inhaltsverzeichnis') }
      expect(page).to have_no_css('#top-right-controls .ctrl')
      click_button('Einstellungen')
      within('#settings-modal') do
        expect(page.all('.settings-menu button').map(&:text)).to eq(%w[Vollbild Playlist Akkorde Farben Schriften Hintergrund])
        click_button('Schliessen')
      end
      within('#bottom-left-controls') do
        expect(page).to have_css('#multiplex-status-button[aria-haspopup="dialog"] use[href="#icon-campfire"]', visible: :all)
      end
      within('#bottom-right-controls') { expect(page).to have_button('Einstellungen') }
      # 🚀 and 🔗 sit in the 🔥 dialog, out of sight until it opens
      expect(page).to have_css('#multiplex-info-modal #live-toggle', visible: :hidden)
      expect(page).to have_css('#multiplex-info-modal #show-qr', visible: :hidden)

      # In no session (nothing stored, no ?live= from a QR code): not even a socket is opened
      expect(page.evaluate_script("window.MULTIPLEX.socket === undefined")).to be true

      # Every script comes from the song book itself, socket.io's client
      # included (style/socketio/): one from the relay's host held up every
      # script after it on a slow connection, and left 🔥 dead without it.
      here = URI(current_url)
      scripts = all('script[src]', visible: :all).map { |script| URI.join(current_url, script[:src]) }
      expect(scripts.map { |src| [src.host, src.port] }.uniq).to eq([[here.host, here.port]])
      expect(page.evaluate_script("typeof io")).to eq('function')

      # Every device derives the relay channel from the session's secret, with
      # sha256.js. The relay only forwards when its own SHA-256 agrees, so it
      # must match Ruby's: across several blocks, and in UTF-8 too.
      ['songs-spec', 'x' * 56, 'Über den Wolken – 🎸' * 5].each do |text|
        expect(page.evaluate_script("sha256Hex(#{text.to_json})")).to eq(Digest::SHA256.hexdigest(text))
      end

      # title-slide + TOC + Introduction + fixture songs
      expect(all('.slides > section', visible: :all).size).to eq(3 + song_count)

      # „Liederbuch lädt …" is gone once Reveal has started, and shows for as
      # long as it hasn't (night.css: until .reveal.ready), from a second on.
      # Last, since taking Reveal's class away is no state to read anything else in.
      # Its display, not Capybara's visibility: for its first second it is
      # transparent anyway, which Cuprite counts as hidden too.
      expect(page.evaluate_script("getComputedStyle(document.getElementById('book-loading')).display")).to eq('none')
      page.execute_script("document.querySelector('.reveal').classList.remove('ready')")
      expect(page).to have_visible('#book-loading')
      expect(page).to have_css('#book-loading', text: 'Liederbuch lädt …')
    end

    it 'centers the title slide content vertically' do
      # section.deck-title-slide has no sub-slides, so it never gets wrapped in
      # a .stack — the flex rule that centers every other top-level section
      # vertically among its children does not apply to it, so it needs its own.
      rects = page.evaluate_script(<<~JS)
        (function() {
          var section = document.querySelector('section.deck-title-slide').getBoundingClientRect();
          var content = document.querySelector('section.deck-title-slide .slide-content').getBoundingClientRect();
          return [section.top, section.height, content.top, content.height];
        })();
      JS
      section_top, section_height, content_top, content_height = rects
      expect(content_top).to be_within(1).of(section_top + (section_height - content_height) / 2)
    end

    it "opens a song's infos from ℹ️ on its title slide, in a dialog of its own, and gives the focus back to ℹ️" do
      # They are no sub-slide: the song begins right after its title
      page.execute_script('Reveal.slide(4, 1)') # Across the universe
      expect(page).to have_css('section.present.level2 > .slide-content > h2', text: 'Intro')

      page.execute_script('Reveal.slide(4, 0)')
      info = 'section#across-the-universe---beatles button.song-info'
      expect(page).to have_css("#{info}[aria-haspopup='dialog'][aria-controls='info-across-the-universe---beatles']", text: 'Infos über das Lied')
      find(info).click
      expect(page).to have_visible('#info-across-the-universe---beatles')
      expect(active_element_id).to eq('info-across-the-universe---beatles-title')
      within('#info-across-the-universe---beatles') do
        expect(page).to have_css('li', text: 'Genre: Pop')
        expect(page).to have_css('pre', text: 'A7sus4')
      end
      # The fingerings below the list, not beside it. Which line each box
      # sits on is a rendered position, out of Capybara's reach
      list_bottom, pre_top = page.evaluate_script(<<~JS)
        (function () {
          var content = document.querySelector('#info-across-the-universe---beatles .song-info-content');
          return [content.querySelector('ul').getBoundingClientRect().bottom,
                  content.querySelector('pre').getBoundingClientRect().top];
        })()
      JS
      expect(pre_top).to be >= list_bottom

      # Reveal listens on the document: nothing pressed inside the dialog reaches it
      press(:right)
      expect(slide_indices).to eq([4, 0])
      press(:escape)
      expect(page).not_to have_visible('#info-across-the-universe---beatles')
      expect(page.evaluate_script('Reveal.isOverview()')).to be false
      expect(page.evaluate_script("document.activeElement.matches('#{info}')")).to be true

      find(info).click
      within('#info-across-the-universe---beatles') { click_button('Schliessen') }
      expect(page).not_to have_visible('#info-across-the-universe---beatles')
      expect(page.evaluate_script("document.activeElement.matches('#{info}')")).to be true

      find(info).click
      backdrop_click('info-across-the-universe---beatles')
      expect(page).not_to have_visible('#info-across-the-universe---beatles')
    end
  end

  # -----------------------------------------------------------------------
  # Slide navigation
  # -----------------------------------------------------------------------
  describe 'slide navigation' do
    before { load_presentation }

    it 'responds to keyboard navigation horizontally and vertically' do
      find('body').send_keys(:right)
      expect(page).to have_css('#TOC.present')

      find('body').send_keys(:right)
      expect(page).to have_css('#einleitung.present')

      find('body').send_keys(:down)
      expect(page).to have_css('section.present h2', text: 'Willkommen')

      # Reveal writes the URL at most once a second; hiding the page (a phone
      # switching apps) writes it at once
      page.evaluate_script("Reveal.slide(3)")
      page.evaluate_script("Reveal.slide(4)")
      current = page.evaluate_script("'#' + Reveal.getSlidePath()")
      expect(page.evaluate_script("location.hash")).not_to eq(current) # else this proves nothing
      page.execute_script(<<~JS)
        Object.defineProperty(document, 'visibilityState', { value: 'hidden', configurable: true });
        document.dispatchEvent(new Event('visibilitychange'));
      JS
      expect(page.evaluate_script("location.hash")).to eq(current)
    end

    it 'keeps the title slide hash-free, adds one navigating off it, and drops it again coming back' do
      # Reveal debounces URL writes up to ~1s (see the comment above), so wait
      # for it rather than reading location.hash once — have_current_path
      # polls until Capybara.default_max_wait_time is exhausted.
      expect(page).to have_current_path(/\A[^#]*\z/, url: true)
      base_url = page.current_url
      # The title slide carries no id any more — see
      # decisions/2026-10-05-title-slide-id-replaced-with-a-class.md.
      expect(base_url).not_to include('#')

      find('body').send_keys(:right) # -> TOC, which does have an id
      expect(page).to have_current_path(%r{#/TOC\z}, url: true)

      find('body').send_keys(:left) # back to the id-less title slide
      expect(page).to have_current_path(Regexp.new("\\A#{Regexp.escape(base_url)}\\z"), url: true)
    end
  end

  # -----------------------------------------------------------------------
  # Reveal's chevrons (on a touch screen they are a screen reader's alone,
  # invisible: mobile_spec.rb, screen_reader_spec.rb)
  # -----------------------------------------------------------------------
  describe 'navigation chevrons' do
    # Loaded straight onto the Introduction, whose title is wide enough to
    # reach the screen edges.
    before do
      visit "#{FixtureBuilder::URL_PATH}#/einleitung"
      wait_for_reveal
    end

    it 'shows them at the screen edges on a desktop, fits the slide between them, and pages the deck on a click' do
      expect(page).to have_css('.reveal .controls[data-controls-layout="edges"]')

      # The content sits between the side chevrons, not under them (to within
      # a pixel: the zoom is rounded to six digits; at full width it ran 44px in)
      gaps = page.evaluate_script(<<~JS)
        (function () {
          var content = Reveal.getCurrentSlide().querySelector('.slide-content').getBoundingClientRect();
          var prev = document.querySelector('.reveal .controls .navigate-left').getBoundingClientRect();
          var next = document.querySelector('.reveal .controls .navigate-right').getBoundingClientRect();
          return [content.left - prev.right, next.left - content.right];
        })()
      JS
      expect(gaps).to all(be > -1)

      # The down chevron pages on, and on a slide that fills the height
      # ("Grundakkorde") the content clears the up and down chevrons too
      2.times { |i| find('.reveal .controls .navigate-down').click; wait_for_js("Reveal.getIndices().v === #{i + 1}") }
      expect(slide_indices).to eq([2, 2])
      expect(page).to have_css('section.present.level2 > .slide-content[data-fitted]')
      gaps = page.evaluate_script(<<~JS)
        (function () {
          var content = Reveal.getCurrentSlide().querySelector('.slide-content').getBoundingClientRect();
          var up = document.querySelector('.reveal .controls .navigate-up').getBoundingClientRect();
          var down = document.querySelector('.reveal .controls .navigate-down').getBoundingClientRect();
          return [content.top - up.bottom, down.top - content.bottom];
        })()
      JS
      expect(gaps).to all(be > -1)

      find('.reveal .controls .navigate-right').click
      wait_for_js("Reveal.getIndices().h === 3")
      expect(slide_indices).to eq([3, 0])
    end
  end

  # -----------------------------------------------------------------------
  # Fading controls
  # -----------------------------------------------------------------------
  describe 'fading controls' do
    # Everywhere else they stay (CONTROLS_STAY, spec_helper.rb); here they
    # fade, sooner than for real, and at once rather than over a second
    before do
      page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument',
                                       source: 'window.CONTROLS_STAY = false; window.CONTROLS_MS = { first: 1500, again: 600 };')
      load_presentation
      page.execute_script(<<~JS)
        var style = document.createElement('style');
        style.textContent = '.ctrl, .reveal .controls { transition: none !important }';
        document.head.appendChild(style);
      JS
    end

    def idle?
      page.evaluate_script("document.body.classList.contains('controls-idle')")
    end

    # Faded out: the class comes after the delay, the opacity after its fade
    def wait_until_idle
      wait_for_js("document.body.classList.contains('controls-idle')", timeout: 4)
      expect(page).to have_no_css('#open-settings')
    end

    # The fade's delay twice over, counted in the page: nothing is to happen
    # meanwhile, so there is no state to wait for
    def after_a_while
      page.evaluate_async_script("var done = arguments[0]; setTimeout(function () { done(document.body.classList.contains('controls-idle')); }, 1200)")
    end

    it 'stays up but for a live scroll, its labels shown at first; in one fades them out, brings them back on a tap anywhere, a moving mouse, the focus or a scroll of the TOC, but not on a swipe or a tap on a chord, and puts them away on the next tap' do
      # At first with their labels, to say what they are
      expect(page).to have_visible('#open-settings')
      expect(tooltip_shown?('go-to-toc')).to be true
      expect(tooltip_shown?('open-settings')).to be true

      # Then the labels go, and the buttons stay: most people at a test
      # evening never knew how to bring them back. Neither a tap nor time
      # puts them away
      wait_for_js("!document.body.classList.contains('controls-intro')", timeout: 4)
      expect(page).to have_no_css('body.controls-intro', visible: :all)
      expect(tooltip_shown?('go-to-toc')).to be false
      expect(page).to have_visible('#open-settings')
      expect(page).to have_visible('.reveal .controls')
      finger_tap(640, 700)
      expect(after_a_while).to be false
      expect(page).to have_visible('#open-settings')

      # While a song is live-scrolled, they fade: the lyrics are read, and the
      # deck moves by itself. For the scroller (as here) and the room alike.
      # The chevrons nobody sees there anyway
      log_in_as_host
      go_to_first_song
      start_live(mode: :self)
      wait_until_idle
      expect(page).to have_no_css('#go-to-toc')

      # A tap where ⚙️ was only brings them back: faded, it lets the tap
      # through to the slide. The next one opens it.
      x, y = center_of('#open-settings')
      finger_tap(x, y)
      expect(page).to have_visible('#open-settings')
      expect(page).not_to have_visible('#settings-modal')
      expect(tooltip_shown?('go-to-toc')).to be false
      finger_tap(x, y)
      expect(page).to have_visible('#settings-modal')
      click_button('Schliessen')
      page.execute_script('document.activeElement.blur()') # back on ⚙️, which would keep it up

      # A swipe doesn't: it pages, and they would be up on every slide
      wait_until_idle
      page.execute_script('Reveal.slide(2, 0)')
      finger_swipe('.reveal', -200)
      wait_for_js('Reveal.getIndices().v === 1')
      expect(idle?).to be true

      # A mouse that moves does
      page.driver.browser.mouse.move(x: 600, y: 400)
      page.driver.browser.mouse.move(x: 620, y: 420)
      expect(page).to have_visible('#open-settings')

      # 🔥 stays while its connection is down, or nobody would notice
      wait_until_idle
      expect(page).to have_no_css('#multiplex-status-button')
      page.execute_script("document.getElementById('multiplex-status-button').classList.add('multiplex-disconnected')")
      expect(page).to have_visible('#multiplex-status-button')
      page.execute_script("document.getElementById('multiplex-status-button').classList.remove('multiplex-disconnected')")

      # The keyboard's focus brings them back, and keeps its own one up.
      # Shift+Tab from the slide's heading, where the focus went with the
      # slide (screen-reader.js): ⚙️ comes first, then 🔥
      expect(page).to have_no_css('#multiplex-status-button')
      2.times { press([:shift, :tab]) }
      expect(active_element_id).to eq('multiplex-status-button')
      expect(idle?).to be false
      wait_until_idle
      expect(page).to have_visible('#multiplex-status-button')

      # Up after a tap, the next one puts them away at once, not when their
      # time is up (only a tap sets controls-dismissed, for a quicker fade).
      # Only now: a tap or a click moves where Shift+Tab above went on from.
      finger_tap(640, 700)
      expect(idle?).to be false
      finger_tap(640, 700)
      expect(idle?).to be true
      expect(page).to have_css('body.controls-dismissed')
      expect(page).to have_no_css('#open-settings')

      # A mouse's click keeps them up: its next move would bring them back
      # anyway
      page.driver.browser.mouse.move(x: 600, y: 400)
      page.driver.browser.mouse.click(x: 620, y: 420)
      expect(idle?).to be false
      wait_until_idle

      # A tap that does something of its own doesn't bring them back: one on
      # a chord, for its fingering, and the one elsewhere that closes it again
      go_to_first_song
      x, y = center_of('section.present button.chord')
      finger_tap(x, y)
      expect(page).to have_css('#chord-tooltip.visible')
      finger_tap(640, 700) # below the fingering, which is large
      expect(page).to have_no_css('#chord-tooltip.visible')
      expect(idle?).to be true

      # A scroll of the table of contents does: that's where a song is
      # picked, not a page turned. Padded, so the fixture's few songs reach
      # past the screen; the finger comes down on a link, which on its own
      # brings nothing back (ACTS).
      page.execute_script("Reveal.slide(1); document.querySelector('#TOC nav ol').style.paddingBottom = '2000px'")
      expect(page).to have_css('#TOC.present')
      wait_until_idle
      finger_swipe('#TOC nav li a', -200)
      wait_for_js("document.getElementById('TOC').scrollTop > 0")
      expect(page.evaluate_script("document.getElementById('TOC').scrollTop")).to be > 0
      expect(page).to have_visible('#open-settings')

      # The live scroll ended, they are back for good. 🔥 pressed from
      # script: it may have faded again by the time a click reached it
      page.execute_script("document.getElementById('multiplex-status-button').click()")
      within('#multiplex-info-modal') { click_button('Live-Scrollen beenden') }
      expect(idle?).to be false
      expect(after_a_while).to be false
      expect(page).to have_visible('#open-settings')
    end
  end

  # -----------------------------------------------------------------------
  # Keyboard shortcuts
  # -----------------------------------------------------------------------
  describe 'keyboard shortcuts' do
    before { load_presentation }

    it 's key does not open the speaker notes popup' do
      page.execute_script("window._openCount = 0; window.open = function() { window._openCount++; }")
      find('body').send_keys('s')
      expect(page.evaluate_script("window._openCount")).to eq(0)
    end

    it 'sets display to flex' do
      expect(page.evaluate_script("Reveal.getConfig().display")).to eq('flex')
    end

    it 'loads no plugins' do
      expect(page.evaluate_script("Reveal.getConfig().plugins")).to eq([])
    end
  end

  # -----------------------------------------------------------------------
  # Slide zoom (style/slide-zoom.js)
  # -----------------------------------------------------------------------
  describe 'slide zoom' do
    before { load_presentation }

    # How far the widest line of the current slide's title stops short of each
    # screen edge, less the content's own padding at the scale it is shown at:
    # [0, 0] for a title that fills the width. Measured on the text's own line
    # boxes (a Range): a wrapped title's box spans the full width either way.
    # Not the ⭐'s label, for a screen reader alone, which runs on far past its
    # 1px box. Wrapped: more lines than children with text, the ⭐ and ℹ️
    # being icons, with none.
    TITLE_FILL = <<~JS.freeze
      (function () {
        var content = Reveal.getCurrentSlide().querySelector('.slide-content');
        var range = document.createRange(), left = Infinity, right = -Infinity, lines = 0, texted = 0;
        Array.prototype.forEach.call(content.children, function (child) {
          var texts = document.createTreeWalker(child, NodeFilter.SHOW_TEXT), text, before = lines;
          while ((text = texts.nextNode())) {
            if (text.parentElement.closest('.visually-hidden')) continue;
            range.selectNodeContents(text);
            Array.prototype.forEach.call(range.getClientRects(), function (r) {
              lines++; left = Math.min(left, r.left); right = Math.max(right, r.right);
            });
          }
          if (lines > before) texted++;
        });
        var padding = parseFloat(getComputedStyle(content).paddingLeft) *
                      content.getBoundingClientRect().width / content.offsetWidth;
        return { wrapped: lines > texted,
                 shortfall: [left - padding, innerWidth - right - padding] };
      })()
    JS

    def expect_wrapped_title_to_fill_the_width
      # The slide is fitted in a frame of its own after it appears; wait for it
      wait_for_js("#{TITLE_FILL}.shortfall.every(function (s) { return Math.abs(s) < 1; })")
      fill = page.evaluate_script(TITLE_FILL)
      expect(fill['wrapped']).to be(true) # else this proves nothing
      expect(fill['shortfall']).to all(be_within(1).of(0))
    end

    # Waits for the content to be fitted at exactly this scale. have_css alone
    # says only that it found none, and the scale it got is what a failure on
    # CI, with no browser at hand to measure it, needs to say.
    def expect_scale(content, scale)
      return if page.has_css?(%(#{content}[style="transform: scale(#{scale});"]), visible: :all)

      actual = page.evaluate_script("document.querySelector(#{content.to_json}).style.transform")
      expect(actual).to eq("scale(#{scale})"), "expected #{content} at scale(#{scale}), but it is at #{actual}"
    end

    # The lines the current slide's heading is set on
    HEADING_LINES = <<~JS.freeze
      (function () {
        var range = document.createRange();
        range.selectNodeContents(Reveal.getCurrentSlide().querySelector('h1'));
        return range.getClientRects().length;
      })()
    JS

    # Every scale that is off, not only the first: a change to what a slide
    # holds moves several at once
    it 'fits the slide on slide change and again on window resize, and a wrapped title by its widest line', :aggregate_failures do
      # A title that changes its wrapping changes its size after the observer
      # reported it; slide-zoom.js must not let the observer report it again
      # in the same frame ("ResizeObserver loop completed with undelivered
      # notifications"). Cuprite doesn't fail on page errors, so collect them.
      page.execute_script("window._errors = []; window.addEventListener('error', function (e) { window._errors.push(e.message); })")

      # The verse and clamp values are exact on every platform (both are pure
      # text — the fonts are bundled, so they render identically). The title
      # slide carries emoji, which Chrome lays out differently across its own
      # builds (see decisions/2026-09-30-emoji-zoom-is-not-reproducible-across-
      # chrome-builds.md); its exact scale therefore only holds locally, so on the
      # CI runner we assert only that the title is zoomed up to fill. The floor
      # sits at 1.1, well clear of 1 (no zoom, or the old stretch cap): fitted
      # between the desktop chevrons on one line, the runner's old, longer
      # title („Lieblings-Songs 🔥🎶🌛") came out at 1.24. „Liedli 🔥🎶🌛" fits
      # one line here and comes out at 2.46, and the ceiling leaves room for
      # the emoji to set that line a little differently.
      if ENV['CI']
        expect(page).to have_css('section.deck-title-slide .slide-content[data-fitted]', visible: :all)
        title_scale = page.evaluate_script("parseFloat(document.querySelector('section.deck-title-slide .slide-content').style.transform.replace('scale(', ''))")
        expect(title_scale).to be_between(1.1, 3)
      else
        expect_scale('section.deck-title-slide .slide-content', '2.45772')
      end

      page.evaluate_script("Reveal.slide(2, 1)")
      expect_scale('section.present.level2 .slide-content', '0.553389')

      # A song's slide ends on a preview of the next one's first line
      # (.next-line), fitted along with the lyrics. It never wraps, like the
      # lyrics: on the first song's Intro (four chords) its preview of a whole
      # line of Strophe 1 is the widest thing on the slide, and the slide is
      # fitted to it, not cut off at the chords' width
      page.evaluate_script("Reveal.slide(3, 1)")
      expect(page).to have_css('section.present.level2 > .slide-content[data-fitted] .next-line', visible: :all)
      preview_lines, preview_overflow, widest = page.evaluate_script(<<~JS)
        (function () {
          var content = Reveal.getCurrentSlide().querySelector('.slide-content');
          var preview = content.querySelector('.next-line');
          var style = getComputedStyle(preview);
          // The text's own width, not its block's (which spans the slide)
          var textWidth = function (el) {
            var range = document.createRange();
            range.selectNodeContents(el);
            return range.getBoundingClientRect().width;
          };
          return [(preview.clientHeight - parseFloat(style.paddingTop)) / parseFloat(style.lineHeight),
                  preview.scrollWidth - preview.clientWidth,
                  textWidth(content.querySelector('p:not(.next-line)')) < textWidth(preview)];
        })()
      JS
      expect(preview_lines).to be_within(0.1).of(1)
      expect(preview_overflow).to eq(0)
      expect(widest).to be true

      # A song's title takes as many lines as make it largest. Here, that's
      # two: on one line, it filled the width and left most of the height
      # empty, and a third line, under it the artist and the ⭐, would cost
      # more height than it saves width.
      page.evaluate_script("Reveal.slide(4, 0)") # Across the universe - Beatles
      expect_scale('section.present.level1 .slide-content', '1.92371')
      expect(page.evaluate_script(HEADING_LINES)).to eq(2)


      page.evaluate_script("Reveal.slide(0, 0)")
      page.driver.browser.resize(width: 480, height: 600)
      page.evaluate_script("window.dispatchEvent(new Event('resize'))") # Cuprite's resize doesn't fire the browser event
      # Below 500px the chevrons are invisible, a screen reader's alone, and
      # leave the slides their room (night.css: --chevron-gutters: none), so
      # the title gets the whole width again
      expect(page).to have_css('.reveal .controls', visible: :hidden)
      # Too long for one line at this width, the title wraps. Its box spans
      # the width while its lines don't, so it is fitted by its widest line,
      # which reaches the screen edges. Measured by the box, it stayed at
      # scale(1), its lines short of the edges (a song's title on an iPad in
      # portrait). The deck's own title, then a song's.
      expect_wrapped_title_to_fill_the_width
      page.evaluate_script("Reveal.slide(5, 0)") # I Have a Dream - ABBA
      expect_wrapped_title_to_fill_the_width

      # On a screen as narrow as a phone held upright, the same title as on
      # the desktop takes three lines: there the width is short, not the height
      page.evaluate_script("Reveal.slide(4, 0)") # Across the universe - Beatles
      expect_scale('section.present.level1 .slide-content', '1.2959')
      expect(page.evaluate_script(HEADING_LINES)).to eq(3)

      # On a screen as wide and short as a phone held sideways, one: every
      # line more would cost more height than it saves width
      page.driver.browser.resize(width: 844, height: 390)
      page.evaluate_script("window.dispatchEvent(new Event('resize'))")
      expect_scale('section.present.level1 .slide-content', '0.946191')
      expect(page.evaluate_script(HEADING_LINES)).to eq(1)

      expect(page.evaluate_script('window._errors')).to eq([])
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end

    it 'fits every slide the overview shows, and the slide picked there as on a direct visit' do
      press(:escape) # Reveal's overview
      expect(page).to have_css('.reveal.overview')
      # The slides the overview reveals are fitted in the next frame, before
      # it paints; this check would otherwise run before that frame
      shown_and_unfitted = <<~JS
        (function () {
          var shown = Array.prototype.filter.call(document.querySelectorAll('#{FITTED_CONTENT}'),
                                                  function (c) { return c.offsetWidth; });
          return [shown.length, shown.filter(function (c) { return !c.hasAttribute('data-fitted'); }).length];
        })()
      JS
      wait_for_js("#{shown_and_unfitted}[1] === 0")
      shown, unfitted = page.evaluate_script(shown_and_unfitted)
      expect(shown).to be > 20 # far more than the current slide and its neighbours
      expect(unfitted).to eq(0)
      # The overview gives each slide the full screen height; the Introduction
      # still gets its own fit, not one capped at 1 by measuring that height
      expect_scale('#einleitung > .slide-content', '2.77854')

      press(:right, :right, :down, :enter) # pick "Willkommen" (2, 1)
      expect(page).to have_no_css('.reveal.overview')
      expect(slide_indices).to eq([2, 1])
      expect_scale('section.present.level2 .slide-content', '0.553389')
    end
  end

  # -----------------------------------------------------------------------
  # Next-line preview (inject_next_line_previews; its fade in shared.css)
  # -----------------------------------------------------------------------
  describe 'next-line preview' do
    before { load_presentation }

    it 'is transparent as its slide is shown and fades in slowly later, stays put while its slide leaves, starts over on every visit, and shows at once for a focused chord or the end of the song' do
      # Imagine's Strophe 1, whose preview is the Bridge's first line. Not yet
      # rendered (display: none, beyond Reveal's view distance): the jump
      # there shows it with no earlier opacity to fade from (@starting-style)
      verse = 'Reveal.getSlide(6, 2)'
      preview = "#{verse}.querySelector('.next-line')"
      fade = <<~JS
        (function () {
          var preview = #{preview}, transition = preview.getAnimations()[0];
          return [getComputedStyle(preview).opacity, transition && transition.transitionProperty,
                  transition && transition.effect.getTiming().delay, transition && transition.effect.getTiming().duration];
        })()
      JS
      expect(page.evaluate_script("getComputedStyle(#{verse}).display")).to eq('none')
      page.evaluate_script("Reveal.slide(6, 2)")
      wait_for_js("Reveal.getIndices().v === 2")
      # Transparent, and a few seconds later it fades in slowly, up to 60%:
      # it keeps the lyrics' own colours (its heading the slide title's), its
      # opacity alone dims it
      expect(page.evaluate_script(fade)).to eq(['0', 'opacity', 3000, 3000])
      finish_next_line_fade
      expect(page.evaluate_script("getComputedStyle(#{preview}).opacity")).to eq('0.6')
      colour = ->(el) { page.evaluate_script("getComputedStyle(#{el}).color") }
      expect(colour.(preview)).to eq(colour.("#{verse}.querySelector('p:not(.next-line)')"))
      expect(colour.("#{preview}.querySelector('.next-line-section')")).to eq(colour.("#{verse}.querySelector('h2')"))

      # Leaving, it keeps what it showed while Reveal moves the slide out
      # (0.8s), rather than snapping away; only then is it reset
      page.evaluate_script("Reveal.slide(6, 3)")
      wait_for_js("Reveal.getIndices().v === 3")
      expect(page.evaluate_script(fade)).to eq(['0.6', 'opacity', 800, 0])
      wait_for_js("getComputedStyle(#{preview}).opacity === '0'")
      expect(page.evaluate_script("getComputedStyle(#{preview}).opacity")).to eq('0')

      # Back on it, it starts over
      page.evaluate_script("Reveal.slide(6, 2)")
      wait_for_js("Reveal.getIndices().v === 2")
      expect(page.evaluate_script(fade)).to eq(['0', 'opacity', 3000, 3000])

      # A chord in it that takes the focus shows it at once, mid-wait
      page.execute_script("#{preview}.querySelector('button.chord').focus()")
      expect(page.evaluate_script("getComputedStyle(#{preview}).opacity")).to eq('0.6')

      # „Ende des Lieds" on the song's last slide has nothing to read ahead:
      # it is there at once, with no wait and no fade
      last = "Reveal.getSlide(6).querySelector('.next-line-end')"
      page.evaluate_script("Reveal.slide(6, Reveal.getIndices(#{last}.closest('section.slide')).v)")
      wait_for_js("Reveal.getCurrentSlide().contains(#{last})")
      expect(page.evaluate_script("[getComputedStyle(#{last}).opacity, #{last}.getAnimations().length]")).to eq(['0.6', 0])
    end
  end

  describe 'slide zoom, on load' do
    it 'never shows a slide before it is fitted, and shows it anyway should the fit never come' do
      # What each animation frame finds on the current slide, sampled from
      # before the page's own scripts run. A frame's sample is taken before its
      # ResizeObserver callbacks (the fit), so a slide Reveal shows unfitted
      # for a single frame would be caught here.
      page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument', source: <<~JS)
        window._frames = [];
        (function sample() {
          var section = document.querySelector('.reveal .slides section.present > section.present') ||
                        document.querySelector('.reveal .slides > section.present');
          var content = section && section.querySelector('.slide-content');
          if (content && getComputedStyle(content).visibility === 'visible') {
            window._frames.push(content.hasAttribute('data-fitted') ? 'fitted' : 'unfitted');
          }
          if (window._frames.length < 30) requestAnimationFrame(sample);
        })();
      JS
      visit "#{FixtureBuilder::URL_PATH}#/2/1"
      wait_for_reveal
      wait_for_js('window._frames.length >= 30')
      frames = page.evaluate_script('window._frames')
      expect(frames.length).to eq(30)
      expect(frames).to all(eq('fitted'))

      # The script failed to load, say: the content shows unfitted after a
      # second, rather than staying invisible
      page.execute_script("Reveal.getCurrentSlide().querySelector('.slide-content').removeAttribute('data-fitted')")
      expect(page).to have_css('section.present.level2 > .slide-content', visible: :hidden)
      expect(page).to have_css('section.present.level2 > .slide-content:not([data-fitted])', visible: true)
    end
  end

  # -----------------------------------------------------------------------
  # TOC navigation
  # -----------------------------------------------------------------------
  describe 'TOC navigation' do
    before { load_presentation }

    it 'has correct structure and navigates on click' do
      expect(page).to have_css('#go-to-toc[href="#/1"]')
      # The Introduction isn't a song and isn't listed.
      expect(all('#TOC a', visible: :all).size).to eq(song_count)

      # By Reveal's jump, not by following the link: a navigation leaves an
      # entry in the history, and makes an iPhone's Safari show its bars again
      history_length = page.evaluate_script('history.length')
      click_link('Inhaltsverzeichnis')
      expect(page).to have_css('#TOC.present')
      expect(page.evaluate_script('history.length')).to eq(history_length)

      click_link 'Imagine - John Lennon'
      expect(page).to have_css('#imagine---john-lennon.present')
    end

    # A corner button is filled where it stands for what is on (night.css):
    # 📖 on the table of contents, ⚙️ while its dialog is open. Hovered by a
    # mouse or focused, it wears a ring in the links' colour.
    it '📖 says so on the table of contents, and takes its list back to the top there' do
      corner = ->(id, property) { page.evaluate_script("getComputedStyle(document.getElementById('#{id}')).#{property}") }
      link_colour = page.evaluate_script("getComputedStyle(document.body).getPropertyValue('--r-link-color').trim()")
      link_rgb = page.evaluate_script("(function (d) { d.style.color = #{link_colour.to_json}; document.body.appendChild(d); var c = getComputedStyle(d).color; d.remove(); return c; })(document.createElement('div'))")

      expect(page).to have_no_css('#go-to-toc[aria-current]', visible: :all)
      expect(corner.('go-to-toc', 'backgroundColor')).not_to eq(link_rgb)
      click_link('Inhaltsverzeichnis')
      expect(page).to have_css('#TOC.present')
      expect(page).to have_css('#go-to-toc[aria-current="page"]') # „aktuelle Seite" to a screen reader
      # Filled, and it stays so with the mouse still on it, where it was
      # pressed (a button under the mouse fills in: this one is filled already)
      expect(corner.('go-to-toc', 'backgroundColor')).to eq(link_rgb)

      # Padded, so the fixture's few songs reach past the screen
      page.execute_script("document.querySelector('#TOC nav ol').style.paddingBottom = '2000px'; document.getElementById('TOC').scrollTop = 400")
      expect(page.evaluate_script("document.getElementById('TOC').scrollTop")).to be > 0
      click_link('Inhaltsverzeichnis')
      wait_for_js("document.getElementById('TOC').scrollTop === 0")
      expect(page.evaluate_script("document.getElementById('TOC').scrollTop")).to eq(0)
      expect(page).to have_css('#TOC.present') # no slide changed

      page.execute_script('Reveal.slide(3)')
      expect(page).to have_no_css('#go-to-toc[aria-current]', visible: :all)

      # ⚙️ filled while its menu is open, and while a screen of it is
      expect(corner.('open-settings', 'backgroundColor')).not_to eq(link_rgb)
      click_button('Einstellungen')
      expect(page).to have_css('#settings-modal[open]', visible: :all)
      expect(corner.('open-settings', 'backgroundColor')).to eq(link_rgb)
      within('#settings-modal') { click_button('Farben') }
      expect(page).to have_css('#colors-modal[open]', visible: :all)
      expect(corner.('open-settings', 'backgroundColor')).to eq(link_rgb)
      within('#colors-modal') { click_button('OK') }
      expect(page).to have_no_css('#colors-modal[open]', visible: :all)
      expect(corner.('open-settings', 'backgroundColor')).not_to eq(link_rgb)

      # The border is always there, so a button doesn't merge with a dark
      # background; under a mouse it fills in, its icon cut out. That is
      # tooltip-hover, which body-controls.html sets for a mouse alone, where
      # there is hover (the QR modal spec hovers for real)
      expect(corner.('open-settings', 'borderTopColor')).to eq(link_rgb)
      page.execute_script("document.getElementById('open-settings').classList.add('tooltip-hover')")
      expect(corner.('open-settings', 'backgroundColor')).to eq(link_rgb)
    end
  end

  # -----------------------------------------------------------------------
  # Chord visibility toggle
  # -----------------------------------------------------------------------
  describe 'chord visibility toggle' do
    before do
      load_presentation
      go_to_first_song
      finish_next_line_fade # its chords count among the slide's visible ones
      settings_screen('Akkorde')
    end

    it 'toggles chord visibility from the settings dialog, and fits the slide again' do
      fitted = 'section.slide.present > .slide-content[style="transform: scale(1.6648);"]'
      expect(page).to have_css(fitted, visible: :all)
      expect(page).to have_no_css('body.chords-hidden')
      within 'section.slide.present' do
        expect(page).to have_css('code')
        expect(page).to have_no_css('code', visible: :hidden)
      end
      expect(page).to have_checked_field('Akkorde anzeigen')

      uncheck('Akkorde anzeigen')
      expect(page).to have_css('body.chords-hidden')
      # With no chords shown, how they sit has nothing to say
      expect(page).to have_field('Akkorde auch mitten im Wort', disabled: true)
      expect(page).to have_field('Griffbild beim Antippen', disabled: true)
      within 'section.slide.present' do
        expect(page).to have_css('code', visible: :hidden)
        expect(page).to have_no_css('code')
        # The chord's button goes with its pill: an empty one would still be
        # a Tab stop
        expect(page).to have_no_css('button.chord')
      end
      # Without its chords the slide's content is smaller, and fitted anew
      expect(page).to have_no_css(fitted, visible: :all)
      expect(page).to have_css('section.slide.present > .slide-content[style^="transform: scale("]', visible: :all)

      check('Akkorde anzeigen')
      expect(page).to have_no_css('body.chords-hidden')
      expect(page).to have_field('Akkorde auch mitten im Wort', disabled: false)
      expect(page).to have_field('Griffbild beim Antippen', disabled: false)
      within 'section.slide.present' do
        expect(page).to have_css('code')
        expect(page).to have_no_css('code', visible: :hidden)
      end
      expect(page).to have_css(fitted, visible: :all)

      # check() leaves the checkbox itself focused (it's what was clicked). The
      # dialog stops a keydown before it ever reaches Reveal, so — unlike a
      # .ctrl button sitting directly on the slide — there's no page-turn race
      # to guard against here: Space just toggles the still-focused checkbox.
      before = slide_indices
      press(:space)
      expect(page).to have_css('body.chords-hidden')
      expect(slide_indices).to eq(before)
    end

    # Mostly a screen reader's settings: VoiceOver stressed a word cut in two
    # by a chord wrongly, and stopped at every chord, a button each
    it 'moves a chord from the middle of a word to its start, and the chords into their line, kept on the device' do
      # „And be[C]lieve me", Strophe 1 of 74-75, not its copy in a preview
      line = <<~JS
        (function () {
          var p = Array.prototype.find.call(document.querySelectorAll('.reveal .slides p:not(.next-line)'), function (p) {
            return p.textContent.indexOf('lieve me') !== -1;
          });
          return p.textContent.match(/And .*lieve me/)[0];
        })()
      JS
      expect(page.evaluate_script(line)).to eq('And beClieve me')
      expect(page).to have_checked_field('Akkorde auch mitten im Wort')
      expect(page).to have_checked_field('Griffbild beim Antippen')

      uncheck('Akkorde auch mitten im Wort')
      expect(page.evaluate_script(line)).to eq('And Cbelieve me')

      # No button: the chord's name is part of its line, which VoiceOver reads
      # in one go (role="text")
      uncheck('Griffbild beim Antippen')
      expect(page).to have_no_css('.reveal .slides button.chord', visible: :all)
      expect(page).to have_css('.reveal .slides [role="text"] > code.c[aria-hidden="true"] + .chord-spoken[lang="en"]', text: 'C major', visible: :all)
      expect(page.evaluate_script(line)).to eq('And C C major believe me')

      # Kept on the device, and laid out so before the slides are fitted
      page.refresh
      wait_for_reveal
      expect(page.evaluate_script(line)).to eq('And C C major believe me')
      expect(page).to have_no_css('.reveal .slides button.chord', visible: :all)

      # Hidden with the chords
      settings_screen('Akkorde')
      expect(page).to have_unchecked_field('Griffbild beim Antippen')
      uncheck('Akkorde anzeigen')
      expect(page.evaluate_script("getComputedStyle(document.querySelector('.chord-spoken')).display")).to eq('none')
      check('Akkorde anzeigen')

      check('Griffbild beim Antippen')
      check('Akkorde auch mitten im Wort')
      expect(page.evaluate_script(line)).to eq('And beClieve me')
      expect(page).to have_css('.reveal .slides button.chord[aria-controls="chord-tooltip"]', visible: :all)
      expect(page.evaluate_script("[localStorage.getItem('chords-in-words'), localStorage.getItem('chord-fingerings')]")).to eq(%w[on on])
    end
  end

  # Most of a room only sings, and never found the switch to hide them. The
  # other examples see them (CHORDS_SHOWN, spec_helper.rb); this one, about
  # the default a reader gets, doesn't
  describe 'chords for a reader' do
    it 'hides them until shown, keeps the Grundakkorde, and keeps the choice on the device' do
      page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument', source: 'window.CHORDS_SHOWN = false;')
      load_presentation
      expect(page).to have_css('body.chords-hidden')
      go_to_first_song
      finish_next_line_fade # the preview's chords too
      within('section.slide.present') { expect(page).to have_no_css('code') }
      # The Einleitung's chord chart is a code block, no chord: it stays
      page.execute_script('Reveal.slide(2, 2)')
      expect(page).to have_css('section.present pre code', text: 'Major:')

      settings_screen('Akkorde')
      expect(page).to have_unchecked_field('Akkorde anzeigen')
      check('Akkorde anzeigen')
      expect(page).to have_no_css('body.chords-hidden')
      page.refresh
      wait_for_reveal
      expect(page).to have_no_css('body.chords-hidden')
      expect(page.evaluate_script("localStorage.getItem('show-chords')")).to eq('on')
    end
  end

  # -----------------------------------------------------------------------
  # Chord pills
  # -----------------------------------------------------------------------
  describe 'chord pills' do
    # Every pill on the slide shown against every other one: the pairs whose
    # boxes overlap, with by how many pixels they do, up and down. Injected,
    # because where boxes sit on screen is nothing a Capybara matcher sees.
    OVERLAPPING_PILLS = <<~JS.freeze
      (function () {
        var pills = Array.from(document.querySelectorAll('section.slide.present button.chord > code'));
        var overlaps = [];
        pills.forEach(function (a, i) {
          var ra = a.getBoundingClientRect();
          pills.slice(i + 1).forEach(function (b) {
            var rb = b.getBoundingClientRect();
            var dx = Math.min(ra.right, rb.right) - Math.max(ra.left, rb.left);
            var dy = Math.min(ra.bottom, rb.bottom) - Math.max(ra.top, rb.top);
            if (dx > 0 && dy > 0) overlaps.push(a.textContent + '/' + b.textContent + ' ' + dy.toFixed(1) + 'px');
          });
        });
        return overlaps;
      })()
    JS

    before { load_presentation }

    # A pill's background covers its font's whole height, ascent to descent:
    # Open Sans's is 1.36em, more than the 1.3em from one line to the next, so
    # stacked lines of chords overlapped (an Intro of chords alone, say).
    it 'never overlap on stacked lines of chords, whatever the font' do
      page.execute_script(<<~JS)
        (function () {
          var solo = Array.from(document.querySelectorAll('section.level2')).find(function (s) {
            return s.querySelector('h2').textContent === 'Solo';
          });
          var i = Reveal.getIndices(solo);
          Reveal.slide(i.h, i.v);
        })();
      JS
      expect(page).to have_css('section.slide.present h2', text: 'Solo')
      expect(page).to have_css('section.slide.present p:not(.next-line) button.chord', count: 13)

      fonts = page.evaluate_script("Array.from(document.querySelectorAll('input[name=\"text-font\"]')).map(function (r) { return r.value; })")
      expect(fonts.length).to be > 20
      # Set on <body> as body-controls.html would, rather than through 21
      # radio buttons, and waited for until the font has arrived: measured
      # before, the pills would still be in the fallback font.
      overlaps = fonts.to_h do |font|
        page.evaluate_async_script(<<~JS, font)
          var done = arguments[arguments.length - 1];
          document.body.dataset.textFont = arguments[0];
          document.body.offsetHeight; // lays it out, so its font starts loading
          document.fonts.ready.then(function () { done(); });
        JS
        [font, page.evaluate_script(OVERLAPPING_PILLS)]
      end
      expect(overlaps.reject { |_font, pairs| pairs.empty? }).to eq({})
    end
  end

  # -----------------------------------------------------------------------
  # Theme and fonts
  # -----------------------------------------------------------------------
  describe 'theme and fonts' do
    def body_background_color
      page.evaluate_script("getComputedStyle(document.body).getPropertyValue('--r-background-color').trim()")
    end

    def font_of(selector)
      page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).fontFamily")
    end

    def computed(selector, property)
      page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).#{property}")
    end

    def rgb(hex)
      "rgb(#{hex.scan(/\h\h/).map(&:hex).join(', ')})"
    end

    # The five pickers, by name, as they show. Read in one go, not found with
    # all() and then read one by one: Ferrum fetches the document anew each
    # time the page reports it stopped loading, which voids every node found
    # before, and Capybara doesn't find a node from all() again. On the Linux
    # runner that fell between the two, right after a scheme was picked (and
    # its fonts loaded): ObsoleteNode, twice in a row.
    def picker_colors
      page.evaluate_script(<<~JS).to_h
        Array.prototype.map.call(document.querySelectorAll('.settings-colors input'), function (picker) {
          return [picker.name, picker.value];
        })
      JS
    end

    # The picker opens the browser's own dialog, which Capybara can't reach:
    # its value set and `input` fired, as the picker does while it is dragged
    def pick_color(name, hex)
      page.execute_script(<<~JS)
        var picker = document.querySelector('.settings-colors input[name=#{name.to_json}]');
        picker.value = #{hex.to_json};
        picker.dispatchEvent(new Event('input', { bubbles: true }));
      JS
    end

    # The fonts on offer, by their radio buttons' values, read in one go: read
    # node by node, Chrome on the CI runner lost the nodes' ids halfway
    # („No node with given id found")
    def font_values(name)
      page.evaluate_script("Array.prototype.map.call(document.querySelectorAll(#{"input[name='#{name}']".to_json}), function (input) { return input.value; })")
    end

    # A family only loads once a rendered text uses it; a missing file ends
    # in 'error', a rule that never applies in 'unloaded'
    def font_loaded(family)
      "Array.from(document.fonts).some(function (f) { return f.family.replace(/\"/g, '') === #{family.to_json} && f.status === 'loaded'; })"
    end

    before { load_presentation }
    after { page.evaluate_script("['theme', 'theme-colors', 'title-font', 'text-font'].forEach(function (k) { localStorage.removeItem(k); })") }

    it 'paints the body in the scheme\'s background itself, so the page isn\'t white until reveal.js has started' do
      # reveal.css gives the body a (white) background only with the class
      # reveal.js puts on it as it starts, after the whole page and its
      # scripts are in: until then, the page was white
      page.execute_script("document.body.classList.remove('reveal-viewport')")
      expect(computed('body', 'backgroundColor')).to eq(rgb('#111111'))
      # And the scheme's, not only Dunkel's
      page.execute_script("document.body.dataset.theme = 'bright'")
      expect(computed('body', 'backgroundColor')).to eq(rgb('#fffad5'))
    end

    it 'switches colours and fonts from the settings dialog, persists them, and restores them on reload' do
      expect(page).to have_no_css('body.theme-light')
      expect(body_background_color).to eq('#111111')

      settings_screen('Farben')
      expect(page).to have_select('theme-select', selected: 'Dunkel')

      select('Hell', from: 'theme-select')
      expect(page).to have_css('body.theme-light[data-theme="bright"]')
      expect(body_background_color).to eq('#fffad5')
      expect(page.evaluate_script("localStorage.getItem('theme')")).to eq('bright')
      settings_screen('Schriften')

      # A font each for the titles and the text, every one for either, the
      # scheme's until then: Hell's Montserrat and Open Sans. Each row shows
      # its font as a picture, so opening the dialog downloads the pictures
      # but no font
      expect(page).to have_checked_field('title-font', with: '')
      expect(page).to have_checked_field('text-font', with: '')
      expect(page).to have_css('body[data-title-font="montserrat"][data-text-font="opensans"]')
      expect(font_of('section.deck-title-slide h1')).to start_with('Montserrat')
      expect(font_values('title-font')).to eq(font_values('text-font'))
      wait_for_js("Array.prototype.every.call(document.querySelectorAll('.settings-fonts img'), function (img) { return img.complete && img.naturalWidth > 0; })")
      expect(page.evaluate_script(<<~JS)).to eq([20, 20])
        (function () {
          var imgs = document.querySelectorAll('.settings-fonts img');
          return [imgs.length, Array.prototype.filter.call(imgs, function (img) { return img.complete && img.naturalWidth > 0; }).length];
        })()
      JS
      expect(page.evaluate_script("performance.getEntriesByType('resource').some(function (e) { return /playfair-display|lora-/.test(e.name); })")).to be false

      # Every font on offer is there to be had: its rule names a family
      # fonts.css has, and that family's files are in style/fonts/
      expect(page).to have_css('section.deck-title-slide > .slide-content[data-fitted]', visible: :all)
      title_scale = page.evaluate_script("document.querySelector('section.deck-title-slide > .slide-content').style.transform")
      { 'title-font' => 'section.deck-title-slide h1', 'text-font' => 'section.deck-title-slide p.author' }.each do |name, selector|
        font_values(name).each do |value|
          choose(name, option: value)
          family = font_of(selector)[/\A"?([^",]+)/, 1]
          wait_for_js(font_loaded(family))
          expect(page.evaluate_script(font_loaded(family))).to be(true), "#{name} #{value.inspect}: #{family} did not load"
        end
      end

      # Picked: the slide is fitted anew; the chords in the lyrics wear the
      # text's font, the code blocks' fingerings stay monospace, or their
      # columns wouldn't line up
      choose('title-font', option: 'playfair')
      choose('text-font', option: 'lora')
      expect(page).to have_css('body[data-title-font="playfair"][data-text-font="lora"]')
      expect(font_of('section.deck-title-slide h1')).to start_with('"Playfair Display"')
      expect(font_of('section.deck-title-slide p.author')).to start_with('Lora')
      expect(font_of('#grundakkorde pre code')).to eq('monospace')
      expect(font_of('.reveal .slides button.chord code')).to start_with('Lora')
      # whichever it is, pictures too
      choose('text-font', option: 'symbole')
      expect(font_of('.reveal .slides button.chord code')).to start_with('"Liedli Symbole"')
      expect(font_of('#grundakkorde pre code')).to eq('monospace')
      choose('text-font', option: 'lora')
      expect(page).to have_no_css("section.deck-title-slide > .slide-content[style=#{title_scale.to_json}]", visible: :all)
      expect(page.evaluate_script("localStorage.getItem('title-font')")).to eq('playfair')

      load_presentation
      expect(page).to have_css('body.theme-light[data-theme="bright"]')
      expect(page).to have_css('body[data-title-font="playfair"][data-text-font="lora"]')

      settings_screen('Schriften')
      expect(page).to have_checked_field('title-font', with: 'playfair')
      expect(page).to have_checked_field('text-font', with: 'lora')
      # The white pictures, darkened for the light dialog
      expect(page.evaluate_script("getComputedStyle(document.querySelector('.settings-fonts img')).filter")).to eq('invert(0.8)')
      settings_screen('Farben')
      expect(page).to have_select('theme-select', selected: 'Hell')
      select('Dunkel', from: 'theme-select')
      expect(page).to have_no_css('body.theme-light')
      expect(page).to have_no_css('body[data-theme]')
      expect(page.evaluate_script("localStorage.getItem('theme')")).to eq('dark')
      settings_screen('Schriften')
      choose('title-font', option: '')
      expect(page).to have_css('body[data-title-font="montserrat"]')
      expect(font_of('section.deck-title-slide h1')).to start_with('Montserrat')

      # A font or a scheme the book no longer offers falls back to the
      # scheme's or Dunkel, and its radio button or option is the one
      # checked, not none
      page.execute_script("localStorage.setItem('text-font', 'gone'); localStorage.setItem('title-font', 'comic'); localStorage.setItem('theme', 'gone')")
      load_presentation
      expect(page).to have_css('body[data-text-font="opensans"]')
      expect(page).to have_no_css('body[data-theme]')
      settings_screen('Schriften')
      expect(page).to have_checked_field('text-font', with: '')
      # The fonts are a list that scrolls, each large enough to read, and it
      # opens scrolled to the one picked, here halfway down
      shown, scrolled = page.evaluate_script(<<~JS)
        (function () {
          var list = document.querySelector('.settings-font-list');
          var box = list.getBoundingClientRect(), row = list.querySelector('input[name="title-font"]:checked').parentNode.getBoundingClientRect();
          return [row.top >= box.top && row.bottom <= box.bottom, list.scrollHeight > list.clientHeight && list.scrollTop > 0];
        })()
      JS
      expect(shown).to be true
      expect(scrolled).to be true
      offered = font_values('text-font') - ['']
      settings_screen('Farben')
      expect(page).to have_select('theme-select', selected: 'Dunkel')

      # Every scheme sets five colours of its own, as its pickers show them,
      # and the page wears them, the dialogs too (a panel in the links'
      # colour, its words in the background's); whether they count as light
      # follows the background. And a font for the text, which holds while the reader's
      # is the scheme's (here), but not for the titles, where the reader
      # picked one (Comic Relief). Graustufen greys out the whole page
      light = %w[bright paper pink rainbow]
      text_fonts = { 'dark' => 'opensans', 'paper' => 'lora', 'terminal' => 'vt323', 'rainbow' => 'comic' }
      schemes = all('#theme-select option').map { |option| [option.text, option.value] } - [%w[Eigene custom]]
      seen = schemes.map do |label, value|
        select(label, from: 'theme-select')
        colors = picker_colors
        expect(colors.keys).to eq(%w[background text title link bold])
        expect(colors.values).to all(match(/\A#\h{6}\z/)), "#{label}: #{colors}"
        expect(computed('body', 'backgroundColor')).to eq(rgb(colors['background']))
        expect(computed('.reveal', 'color')).to eq(rgb(colors['text']))
        expect(computed('section.deck-title-slide h1', 'color')).to eq(rgb(colors['title']))
        expect(computed('#colors-modal .modal-box', 'backgroundColor')).to eq(rgb(colors['link']))
        expect(computed('#colors-modal .modal-box', 'color')).to eq(rgb(colors['background']))
        expect(page).to(light.include?(value) ? have_css('body.theme-light') : have_no_css('body.theme-light'))
        expect(page).to have_css('body[data-title-font="comic"]')
        expect(offered).to include(find('body')['data-text-font']), "#{label}: #{find('body')['data-text-font']}"
        expect(page).to have_css(%(body[data-text-font="#{text_fonts[value]}"])) if text_fonts[value]
        expect(computed('html', 'filter')).to eq(value == 'grayscale' ? 'grayscale(1)' : 'none')
        colors
      end
      expect(seen.uniq.size).to eq(schemes.size)
      expect(font_of('section.deck-title-slide p.author')).to start_with('"Comic Relief"') # Kunterbunt's, the last

      # A colour picked makes them the reader's own, the other four the
      # scheme's they were picked from, and its fonts. The dialog wears them,
      # and whether they are light follows the background
      settings_screen('Schriften')
      choose('title-font', option: '')
      settings_screen('Farben')
      select('Kunterbunt', from: 'theme-select')
      expect(page).to have_css('body.theme-light[data-title-font="nabla"][data-text-font="comic"]')
      rainbow = picker_colors
      pick_color('background', '#203040')
      expect(page).to have_select('theme-select', selected: 'Eigene')
      expect(page).to have_css('body[data-theme="custom"][data-title-font="nabla"][data-text-font="comic"]')
      expect(page).to have_no_css('body.theme-light')
      expect(computed('body', 'backgroundColor')).to eq('rgb(32, 48, 64)')
      expect(computed('section.deck-title-slide h1', 'color')).to eq(rgb(rainbow['title']))
      expect(computed('#colors-modal .modal-box', 'color')).to eq('rgb(32, 48, 64)')
      own = rainbow.merge('background' => '#203040')
      expect(page.evaluate_script("localStorage.getItem('theme')")).to eq('custom')
      expect(JSON.parse(page.evaluate_script("localStorage.getItem('theme-colors')"))).to eq(own.merge('title-font' => 'nabla', 'text-font' => 'comic'))

      # A scheme picked again leaves them be: „Eigene" brings them back
      select('Dunkel', from: 'theme-select')
      expect(page).to have_no_css('body[data-theme]')
      expect(picker_colors['background']).to eq('#111111')
      select('Eigene', from: 'theme-select')
      expect(picker_colors).to eq(own)
      expect(computed('body', 'backgroundColor')).to eq('rgb(32, 48, 64)')

      # and so does a reload, before the dialog is ever opened
      load_presentation
      expect(page).to have_css('body[data-theme="custom"][data-title-font="nabla"]')
      expect(computed('body', 'backgroundColor')).to eq('rgb(32, 48, 64)')
      settings_screen('Farben')
      expect(page).to have_select('theme-select', selected: 'Eigene')
      expect(picker_colors).to eq(own)

      # Stored colours that aren't five of them as #rrggbb are none: Dunkel
      page.execute_script("localStorage.setItem('theme-colors', JSON.stringify({ background: 'red' }))")
      load_presentation
      expect(page).to have_no_css('body[data-theme]')
      expect(computed('body', 'backgroundColor')).to eq('rgb(17, 17, 17)')

      # With site data blocked, touching storage throws: the colours switch all the same
      using_session(:no_storage) do
        page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument', source: <<~JS)
          ['localStorage', 'sessionStorage'].forEach(function (name) {
            Object.defineProperty(window, name, { get: function () { throw new DOMException('blocked', 'SecurityError'); } });
          });
        JS
        load_presentation
        expect { page.evaluate_script('localStorage') }.to raise_error(Ferrum::JavaScriptError)
        settings_screen('Farben')
        select('Hell', from: 'theme-select')
        expect(page).to have_css('body.theme-light')
        # The reader's own colours outlast another scheme tried, if not a reload
        pick_color('title', '#ff0000')
        expect(computed('section.deck-title-slide h1', 'color')).to eq('rgb(255, 0, 0)')
        select('Dunkel', from: 'theme-select')
        select('Eigene', from: 'theme-select')
        expect(computed('section.deck-title-slide h1', 'color')).to eq('rgb(255, 0, 0)')
        expect(computed('body', 'backgroundColor')).to eq('rgb(255, 250, 213)') # Hell's
        settings_screen('Schriften')
        choose('title-font', option: 'oswald')
        expect(page).to have_css('body[data-title-font="oswald"]')
      end
    end
  end

  # -----------------------------------------------------------------------
  # Background image
  # -----------------------------------------------------------------------
  describe 'background image' do
    # print.html's title picture, 1920×1080: small enough to be kept as it is
    def picture_path
      File.expand_path('../../style/background.jpg', __dir__)
    end

    # Handed to the file input as if picked there: blob is a JS expression
    def pick(blob, name)
      page.execute_script(<<~JS)
        Promise.resolve(#{blob}).then(function (blob) {
          var files = new DataTransfer();
          files.items.add(new File([blob], #{name.to_json}, { type: blob.type }));
          var input = document.getElementById('background-input');
          input.files = files.files;
          input.dispatchEvent(new Event('change'));
        });
      JS
    end

    def drawn_picture(width, height)
      <<~JS
        new Promise(function (resolve) {
          var canvas = document.createElement('canvas');
          canvas.width = #{width};
          canvas.height = #{height};
          var g = canvas.getContext('2d');
          g.fillStyle = '#4a90d9';
          g.fillRect(0, 0, canvas.width, canvas.height);
          canvas.toBlob(resolve, 'image/png');
        })
      JS
    end

    def stored
      page.evaluate_script("localStorage.getItem('background-image')")
    end

    def stored_size
      page.evaluate_async_script(<<~JS)
        var done = arguments[0], img = new Image();
        img.onload = function () { done([img.naturalWidth, img.naturalHeight]); };
        img.src = localStorage.getItem('background-image');
      JS
    end

    # A colour as [r, g, b, alpha]: one mixed from the scheme's colours comes
    # back from getComputedStyle in a form of its own, so it is read off a
    # pixel painted in it
    def rgba(colour_js)
      page.evaluate_script(<<~JS)
        (function () {
          var g = document.createElement('canvas').getContext('2d');
          g.fillStyle = #{colour_js};
          g.fillRect(0, 0, 1, 1);
          var p = g.getImageData(0, 0, 1, 1).data;
          return [p[0], p[1], p[2], Math.round(p[3] / 255 * 100) / 100];
        })()
      JS
    end

    # Within one step a channel: a see-through pixel's channels are rounded
    def expect_colour(actual, expected)
      actual.zip(expected).each_with_index { |(a, e), i| expect(a).to be_within(i < 3 ? 1 : 0.01).of(e) }
    end

    # The veil over the picture
    def veil_color
      rgba("getComputedStyle(document.getElementById('background-image'), '::after').backgroundColor")
    end

    # Its own screen of ⚙️'s menu, which closes first
    def open_background
      settings_screen('Hintergrund')
      expect(page).to have_visible('#background-modal')
    end

    def pick_scheme(label)
      settings_screen('Farben')
      select(label, from: 'theme-select')
      within('#colors-modal') { click_button('OK') }
    end

    # Of the copy of the picture shown
    def layer_style(property)
      page.evaluate_script("getComputedStyle(document.querySelector('#background-image .current')).#{property}")
    end

    def style_of(selector, property, pseudo = nil)
      page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json}), #{pseudo.to_json}).#{property}")
    end

    # The picture's offset once it has glided or faded there
    def picture_offset
      wait_for_js("!document.querySelector('#background-image .arriving') && document.querySelector('#background-image .current').getAnimations().length === 0", timeout: 5)
      page.evaluate_script(<<~JS)
        (function () {
          var m = new DOMMatrix(getComputedStyle(document.querySelector('#background-image .current')).transform);
          return [m.e + 0, m.f + 0]; // + 0: CDP hands back -0 as nothing
        })()
      JS
    end

    # Where it should be: y from 0, its top edge at the screen's top, to 1,
    # its bottom edge at the screen's bottom; never sideways
    def expect_offset(y)
      x, actual = picture_offset
      expect(x).to eq(0)
      room = page.evaluate_script("document.querySelector('#background-image .current').offsetHeight - innerHeight")
      expect(room).to be > 0
      expect(actual).to be_within(0.5).of(-room * y)
    end

    def picture_edges
      picture_offset # once it has come to rest
      page.evaluate_script("(function () { var r = document.querySelector('#background-image .current').getBoundingClientRect(); return [r.top + 0, r.bottom, innerHeight]; })()")
    end

    # Pages there and says whether the picture's other copy fades in
    def go(h, v)
      page.evaluate_script("(Reveal.slide(#{h}, #{v}), !!document.querySelector('#background-image .arriving'))")
    end

    before { load_presentation }
    after do
      page.execute_script("['background-image', 'background-veil', 'background-parallax', 'theme'].forEach(function (k) { localStorage.removeItem(k); })")
      page.driver.browser.page.command('Emulation.setEmulatedMedia', features: [])
    end

    it 'shows a picture picked in its dialog behind the slides, kept in this browser only, and removes it again' do
      expect(page).to have_no_css('body.custom-background')
      expect(page).not_to have_visible('#background-image')
      # A dialog of its own, from the settings' „Hintergrund"; the settings
      # close first, so the focus returns to ⚙️ afterwards. It keeps its keys
      # from Reveal, closes on Esc, OK and outside, and leaves the slides
      # around it in view: no backdrop
      open_background
      expect(page).not_to have_visible('#settings-modal')
      expect(active_element_id).to eq('background-title')
      expect(rgba("getComputedStyle(document.getElementById('background-modal'), '::backdrop').backgroundColor")).to eq([0, 0, 0, 0])
      indices = slide_indices
      press(:right)
      expect(slide_indices).to eq(indices)
      press(:escape)
      expect(page).not_to have_visible('#background-modal')
      expect(page.evaluate_script('Reveal.isOverview()')).to be false
      expect(active_element_id).to eq('open-settings')
      open_background
      backdrop_click('background-modal')
      expect(page).not_to have_visible('#background-modal')
      open_background
      expect(page).to have_button('Bild wählen …')
      expect(page).to have_no_button('Entfernen')

      attach_file('background-input', picture_path, make_visible: true)
      expect(page).to have_css('body.custom-background')
      expect(page).to have_visible('#background-image')
      # Under a veil of the colours' background, from the browser's own
      # storage: a data URL, nothing that was sent anywhere
      expect_colour(veil_color, [17, 17, 17, 0.7])
      expect(page.evaluate_script("Array.prototype.map.call(document.querySelectorAll('#background-image img'), function (img) { return img.getAttribute('src').slice(0, 23); })")).to eq(['data:image/jpeg;base64,'] * 2)
      expect(stored).to start_with('data:image/jpeg;base64,')
      expect(stored_size).to eq([1920, 1080])
      expect(page).to have_button('Entfernen')
      expect(page).not_to have_visible('#background-message')

      # A phone's photo is shrunk to 2048 pixels on its longer side
      before = stored.length
      pick(drawn_picture(3000, 4000), 'foto.png')
      wait_for_js("localStorage.getItem('background-image').length !== #{before}")
      expect(stored).to start_with('data:image/jpeg;base64,')
      expect(stored_size).to eq([1536, 2048])

      # A file the browser can't read changes nothing, and says so
      before = stored
      pick("new Blob(['kein Bild'], { type: 'image/jpeg' })", 'kaputt.jpg')
      expect(page).to have_css('#background-message', text: 'Dieses Bild kann der Browser nicht öffnen.')
      expect(page).to have_css('body.custom-background')
      expect(stored).to eq(before)
      click_button('OK')

      # Another scheme veils it in its own background
      pick_scheme('Hell')
      expect_colour(veil_color, [255, 250, 213, 0.7])
      pick_scheme('Nachtblau')
      expect_colour(veil_color, [13, 27, 42, 0.7])
      pick_scheme('Dunkel')

      # The table of contents' own background would show over the picture as
      # a band and a column: the filter bar wears the veil, the stars wear no
      # fade, and a long title fades out by its own letters
      load_presentation
      expect(page).to have_css('body.custom-background')
      page.evaluate_script('Reveal.slide(1)')
      expect_colour(rgba("getComputedStyle(document.getElementById('toc-filter')).backgroundColor"), [17, 17, 17, 0.7])
      expect(style_of('#toc-filter', 'backdropFilter')).to start_with('blur(')
      expect(style_of('#TOC ol li a', 'backgroundClip')).to eq('text')
      expect(style_of('#TOC ol li a', 'webkitTextFillColor')).to eq('rgba(0, 0, 0, 0)')
      expect(style_of('#TOC ol li a', 'backgroundImage')).to start_with('linear-gradient(to right, ')
      expect(style_of('#TOC ol li button.song-wish', 'backgroundImage')).to eq('none')

      open_background
      click_button('Entfernen')
      expect(page).to have_no_css('body.custom-background')
      expect(page).not_to have_visible('#background-image')
      expect(stored).to be_nil
      expect(page).to have_no_button('Entfernen')
      expect(active_element_id).to eq('background-choose') # not lost with the button pressed
      click_button('OK')
      # The table of contents as it was
      expect(style_of('#TOC ol li button.song-wish', 'backgroundImage')).to start_with('linear-gradient(')
      expect(style_of('#TOC ol li a', 'backgroundClip')).to eq('border-box')

      load_presentation
      expect(page).to have_no_css('body.custom-background')

      # With site data blocked, the picture shows all the same, until a reload
      using_session(:no_storage_background) do
        page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument', source: <<~JS)
          ['localStorage', 'sessionStorage'].forEach(function (name) {
            Object.defineProperty(window, name, { get: function () { throw new DOMException('blocked', 'SecurityError'); } });
          });
        JS
        load_presentation
        open_background
        attach_file('background-input', picture_path, make_visible: true)
        expect(page).to have_css('body.custom-background')
        expect(page).to have_css('#background-message', text: 'Das Bild konnte nicht gespeichert werden und gilt nur bis zum Neuladen.')
      end
    end

    it 'lets the reader set the veil over the picture, and move the picture along with the slides' do
      open_background
      # Neither without a picture to veil or move
      expect(page).to have_no_field('Schleier')
      expect(page).to have_no_field('Hintergrund-Bewegung (Parallax) aktivieren')
      attach_file('background-input', picture_path, make_visible: true)
      expect(page).to have_field('Schleier', with: '70')
      expect(page).to have_unchecked_field('Hintergrund-Bewegung (Parallax) aktivieren')

      # The arrow keys move the slider, not the deck; the dialog stays, the
      # slides around it show the veil
      indices = slide_indices
      page.execute_script("document.getElementById('background-veil').focus()") # a click would move it
      press(:left, :left)
      expect(page).to have_field('Schleier', with: '60')
      expect_colour(veil_color, [17, 17, 17, 0.6])
      expect(slide_indices).to eq(indices)
      expect(page).to have_visible('#background-modal')
      click_button('OK')
      # Another scheme's veil follows it
      pick_scheme('Hell')
      expect_colour(veil_color, [255, 250, 213, 0.6])
      pick_scheme('Dunkel')

      # Up as one goes down a song's slides. The fixture's song at h = 3 has
      # 11 sub-slides
      open_background
      check('Hintergrund-Bewegung (Parallax) aktivieren')
      expect(page).to have_css('body.background-parallax')
      expect(page.evaluate_script("localStorage.getItem('background-parallax')")).to eq('on')
      click_button('OK')
      # This picture in landscape: as wide as the screen, three tenths taller
      # than it, and cut off at the sides for that
      expect(layer_style('width')).to eq("#{page.evaluate_script('innerWidth')}px")
      expect(layer_style('height')).to eq("#{(page.evaluate_script('innerHeight') * 1.3).round}px")
      # With reveal.js's own timing, as the slide moves
      expect(layer_style('transitionDuration')).to eq('0.8s')
      # The table of contents and a song's title slide both start at the top,
      # so a jump between them moves nothing; back up a song it glides, but
      # to another song's top, or the table of contents, it fades
      expect(go(1, 0)).to be false
      expect_offset(0)
      expect(go(3, 0)).to be false
      expect_offset(0)
      expect(go(3, 4)).to be false
      expect_offset(4 / 10.0)
      expect(go(3, 0)).to be false
      expect_offset(0)
      expect(go(3, 4)).to be false
      expect(go(5, 0)).to be true
      expect_offset(0)
      expect(go(3, 4)).to be true
      expect_offset(4 / 10.0)
      expect(go(1, 0)).to be true
      expect_offset(0)
      expect(go(3, 4)).to be true

      # A reload finds it in place, not on its way there; the veil and the
      # movement kept, like the picture
      visit 'about:blank' # else only the hash changes, and the deck pages there
      visit "#{FixtureBuilder::URL_PATH}#/3/4"
      wait_for_reveal
      wait_for_js("document.querySelector('#background-image .current').classList.contains('placed')")
      expect(page.evaluate_script("document.querySelector('#background-image .current').getAnimations().length")).to eq(0)
      expect_offset(4 / 10.0)
      expect_colour(veil_color, [17, 17, 17, 0.6])
      open_background
      expect(page).to have_field('Schleier', with: '60')
      expect(page).to have_checked_field('Hintergrund-Bewegung (Parallax) aktivieren')

      # A picture in portrait goes a long way: as wide as the screen, as tall as
      # that makes it, from its top edge at the screen's top on the song's
      # title to its bottom edge at the screen's bottom on its last slide
      pick(drawn_picture(1000, 2000), 'hochformat.png')
      wait_for_js("document.querySelector('#background-image .current').naturalHeight === 2000")
      click_button('OK')
      expect(layer_style('height')).to eq("#{page.evaluate_script('innerWidth') * 2}px")
      go(3, 0)
      top, _bottom, _height = picture_edges
      expect(top).to be_within(0.5).of(0)
      go(3, 11)
      _top, bottom, height = picture_edges
      expect(bottom).to be_within(0.5).of(height)

      # Not for a reader who asked for less motion: neither glide nor fade
      page.driver.browser.page.command('Emulation.setEmulatedMedia', features: [{ name: 'prefers-reduced-motion', value: 'reduce' }])
      expect(layer_style('transform')).to eq('none')
      expect(layer_style('height')).to eq("#{page.evaluate_script('innerHeight')}px")
      expect(go(1, 0)).to be false

      # Without a picture, nothing to veil or move
      open_background
      click_button('Entfernen')
      expect(page).to have_no_field('Schleier')
      expect(page).to have_no_field('Hintergrund-Bewegung (Parallax) aktivieren')
    end
  end

  # -----------------------------------------------------------------------
  # Settings dialog
  # -----------------------------------------------------------------------
  describe 'settings dialog' do
    before { load_presentation }

    it 'keeps the keys to itself, and closes on Esc, close button and outside click' do
      expect(page).not_to have_visible('#settings-modal')
      expect(page).to have_css('#open-settings[aria-haspopup="dialog"]')

      click_button('Einstellungen')
      expect(page).to have_visible('#settings-modal')
      expect(active_element_id).to eq('settings-title')

      # Reveal listens on the document: nothing pressed inside the dialog reaches it
      before = slide_indices
      press(:right)
      expect(slide_indices).to eq(before)
      press(:escape)
      expect(page).not_to have_visible('#settings-modal')
      expect(page.evaluate_script("Reveal.isOverview()")).to be false
      expect(active_element_id).to eq('open-settings')

      click_button('Einstellungen')
      click_button('Schliessen')
      expect(page).not_to have_visible('#settings-modal')

      click_button('Einstellungen')
      expect(page).to have_visible('#settings-modal')
      # A menu, so above ⚙️, where it was opened, its right edge on ⚙️'s
      menu, gear = page.evaluate_script(<<~JS)
        ['#settings-modal .modal-box', '#open-settings'].map(function (selector) {
          var r = document.querySelector(selector).getBoundingClientRect();
          return { right: r.right, top: r.top, bottom: r.bottom };
        })
      JS
      expect(menu['bottom']).to be < gear['top']
      expect(menu['right']).to be_within(1).of(gear['right'])
      backdrop_click('settings-modal')
      expect(page).not_to have_visible('#settings-modal')

      # Each thing to set is a screen of its own: the menu closes first, and
      # from the screen the focus goes back to ⚙️. Like the menu, it keeps
      # its keys, and closes on OK, Esc and outside (Hintergrund: its own
      # example)
      %w[Akkorde Farben Schriften].each do |screen|
        settings_screen(screen)
        expect(page).not_to have_visible('#settings-modal')
        dialog = find('dialog.settings-screen[open]')
        expect(active_element_id).to eq(dialog['aria-labelledby'])
        press(:right)
        expect(slide_indices).to eq(before)
        within(dialog) { click_button('OK') }
        expect(page).to have_no_css('dialog.settings-screen[open]')
        expect(active_element_id).to eq('open-settings')
        settings_screen(screen)
        press(:escape)
        expect(page).to have_no_css('dialog.settings-screen[open]')
        expect(page.evaluate_script("Reveal.isOverview()")).to be false
        settings_screen(screen)
        backdrop_click(dialog['id'])
        expect(page).to have_no_css('dialog.settings-screen[open]')
      end
    end
  end

  # -----------------------------------------------------------------------
  # Links on a slide (external_links in lib/build_helpers.rb)
  # -----------------------------------------------------------------------
  describe 'links' do
    before { load_presentation }

    it 'plays a YouTube video in a dialog and opens any other link in a new tab, never leaving the song book' do
      # A song's links are in its infos, which ℹ️ on its title slide opens
      page.execute_script('Reveal.slide(4, 0)') # Across the universe
      info = 'section#across-the-universe---beatles button.song-info'
      infos = '#info-across-the-universe---beatles'
      find(info).click
      # A tab site refuses to be framed: it gets a tab of its own
      expect(page).to have_css("#{infos} a[target='_blank'][rel='noopener']", text: 'Tab-Quelle')

      # The players' real addresses are YouTube's (the unit spec and the golden
      # pin them), and so are the links': here both point at blank pages, so
      # that nothing leaves the machine, not even when the dialog fails to open
      page.execute_script(<<~JS)
        document.querySelectorAll('#info-across-the-universe---beatles a[data-video]').forEach(function(a, i) {
          a.dataset.video = 'about:blank#video-' + i;
          a.href = 'about:blank#page-' + i;
        });
      JS
      before = slide_indices

      # The infos close first, so the focus goes back to ℹ️ in the end
      within(infos) { click_link('Lied auf YouTube') }
      expect(page).to have_visible('#video-modal')
      expect(page).not_to have_visible(infos)
      within('#video-modal') do
        expect(page).to have_css('h2', text: 'Lied auf YouTube')
        expect(page).to have_css('iframe[src="about:blank#video-0"][title="Lied auf YouTube"][allowfullscreen]')
      end
      expect(active_element_id).to eq('video-title')

      # Reveal listens on the document: nothing pressed inside the dialog reaches it
      press(:right)
      expect(slide_indices).to eq(before)
      press(:escape)
      expect(page).not_to have_visible('#video-modal')
      expect(page.evaluate_script("Reveal.isOverview()")).to be false
      # The player goes with the dialog, and the video with it
      expect(page).to have_no_css('#video-frame iframe', visible: :all)
      expect(page.evaluate_script("document.activeElement.matches('#{info}')")).to be true

      # Each link plays its own video, under its own name
      find(info).click
      within(infos) { click_link('Gitarren-Tutorial') }
      within('#video-modal') do
        expect(page).to have_css('h2', text: 'Gitarren-Tutorial')
        expect(page).to have_css('iframe[src="about:blank#video-1"]')
      end
      within('#video-modal') { click_button('Schliessen') }
      expect(page).not_to have_visible('#video-modal')
      expect(page).to have_no_css('#video-frame iframe', visible: :all)

      find(info).click
      within(infos) { click_link('Lied auf YouTube') }
      expect(page).to have_visible('#video-modal')
      backdrop_click('video-modal')
      expect(page).not_to have_visible('#video-modal')
    end
  end

  # -----------------------------------------------------------------------
  # Vollbild (↕️)
  # -----------------------------------------------------------------------
  describe 'Vollbild' do
    # In ⚙️'s menu, which closes as it is pressed
    def toggle_pressed
      find('#fullscreen-toggle', visible: :all)['aria-pressed']
    end

    def press_vollbild
      click_button('Einstellungen')
      within('#settings-modal') { click_button('Vollbild') }
      expect(page).not_to have_visible('#settings-modal')
    end

    # The icon „Vollbild" shows: arrows pointing out, or in while a press
    # leaves Vollbild
    def toggle_icon
      page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll('#fullscreen-toggle svg.icon'))
          .filter(function (icon) { return getComputedStyle(icon).display !== 'none'; })
          .map(function (icon) { return icon.querySelector('use').getAttribute('href'); })
      JS
    end

    def current_scale
      page.evaluate_script("Reveal.getCurrentSlide().querySelector('.slide-content').style.transform")
    end

    # How far +selector+'s bottom edge sits above the window's
    def bottom_gap(selector)
      page.evaluate_script("innerHeight - document.querySelector(#{selector.to_json}).getBoundingClientRect().bottom")
    end

    it 'uses the Fullscreen API where there is one, and leaves it again on a second press' do
      load_presentation
      expect(toggle_pressed).to eq('false')
      expect(toggle_icon).to eq(['#icon-arrows-maximize'])

      press_vollbild
      wait_for_js('document.fullscreenElement === document.documentElement')
      expect(page.evaluate_script('document.fullscreenElement === document.documentElement')).to be true
      expect(toggle_pressed).to eq('true')
      expect(toggle_icon).to eq(['#icon-arrows-minimize'])
      expect(page).to have_css('#fullscreen-runway', visible: :hidden) # that one is for the iPhone

      press_vollbild
      wait_for_js('!document.fullscreenElement')
      expect(page.evaluate_script('document.fullscreenElement')).to be_nil
      expect(toggle_pressed).to eq('false')
      expect(toggle_icon).to eq(['#icon-arrows-maximize'])
    ensure
      page.execute_script('if (document.fullscreenElement) document.exitFullscreen()')
    end

    it "on an iPhone, lends the page a runway to swipe Safari's bars away, keeps them away while the deck pages, and gives the room back on a second press" do
      # ?runway: as on an iPhone, which has no Fullscreen API for a page. Basic
      # chords (2, 2) is fitted by its height, so it grows with the room.
      visit "#{FixtureBuilder::URL_PATH}?runway#/2/2"
      wait_for_reveal
      # Safari's vh never follows its bars, so the runway's height stays put as
      # they go, while in Chrome it would grow with the window. Pinned in px,
      # only the deck, pinned to the screen, changes size, as on the iPhone.
      page.execute_script(<<~JS)
        var style = document.createElement('style');
        style.textContent = '.runway-step { min-height: 800px } #fullscreen-runway { padding-bottom: 8000px }';
        document.head.appendChild(style);
      JS
      gear_gap = bottom_gap('#open-settings')

      # Like a dialog: it starts at its title, though the menu closed as it
      # opened, keeps the keys from Reveal, and Esc closes it without opening
      # the overview, the focus back on ⚙️
      press_vollbild
      expect(page).to have_visible('#fullscreen-runway')
      expect(active_element_id).to eq('runway-title')
      expect(page).not_to have_visible('.runway-tip') # only once the bars are gone
      press(:right)
      expect(slide_indices).to eq([2, 2])
      press(:escape)
      expect(page).not_to have_visible('#fullscreen-runway')
      expect(page.evaluate_script('Reveal.isOverview()')).to be false
      expect(page.evaluate_script("document.documentElement.classList.contains('fullscreen-runway')")).to be false
      expect(active_element_id).to eq('open-settings')

      # Open, the page itself scrolls, while the deck stays pinned to the screen
      press_vollbild
      expect(page).to have_visible('#fullscreen-runway')
      expect(page.evaluate_script('document.scrollingElement.scrollHeight > innerHeight * 5')).to be true
      expect(page.evaluate_script("getComputedStyle(document.querySelector('.reveal')).position")).to eq('fixed')
      fitted_with_bars = current_scale
      page.scroll_to(0, 300) # the finger's swipe down

      # Safari's bars going away make the window taller. Chrome has none, so a
      # taller window stands in for them; Cuprite's resize doesn't fire the
      # browser's event (see 'slide zoom').
      page.driver.browser.resize(width: 1280, height: 880)
      page.execute_script("window.dispatchEvent(new Event('resize'))")
      # It says so, and waits for OK; Esc would do the same
      expect(page).to have_css('#runway-success-text', text: 'Gut gemacht!')
      expect(active_element_id).to eq('runway-success-text')
      # Then the alternative, with a picture of Safari's menu: post_process_index
      # gave its src the assets path the page is served with, so it loads
      expect(page).to have_css('.runway-tip', text: 'Teilen → Zum Home-Bildschirm')
      expect(page).to have_css('img.runway-tip-image[src="/style/zum-home-bildschirm.png"]')
      wait_for_js("document.querySelector('.runway-tip-image').complete")
      expect(page.evaluate_script("document.querySelector('.runway-tip-image').naturalWidth")).to eq(598)
      expect(toggle_pressed).to eq('true')
      expect(page).to have_no_css('#fullscreen-runway.runway-done', visible: :all)
      click_button('OK')
      expect(page).to have_css('#fullscreen-runway.runway-done', visible: :hidden)
      expect(page).not_to have_visible('#runway-ok')
      expect(active_element_id).to eq('open-settings')
      # The runway keeps its room: a page back to one screen would scroll to
      # the top, which brings Safari's bars right back
      expect(page.evaluate_script('scrollY')).to eq(300)
      # The bottom corners rose out of the strip Safari's bottom bar left
      # behind, where a tap brings the bars back: by as much as the window grew
      expect(bottom_gap('#open-settings')).to be_within(0.5).of(gear_gap + 80)
      # The deck grew with the room, and fitted its slide to it, though <html> didn't
      wait_for_js("Reveal.getCurrentSlide().querySelector('.slide-content').style.transform !== #{fitted_with_bars.to_json}")
      expect(current_scale).not_to eq(fitted_with_bars)

      # Nor does a finger scroll the page, where .reveal's touch-action doesn't
      # reach: a corner button beside the deck, or a code block (overflow: auto,
      # a scroll container of its own). A swipe down there scrolled the page up,
      # and Safari brings its bars back on that. On the code block, Reveal pages
      # instead, as anywhere else on the slide.
      finger_swipe('#open-settings', 200)
      finger_swipe('section.present pre code', 200)
      wait_for_js('Reveal.getIndices().v === 1')
      expect(slide_indices).to eq([2, 1])
      expect(page.evaluate_script('scrollY')).to eq(300)

      # The deck pages as ever, and its keys don't scroll the page
      page.driver.browser.mouse.move(x: 640, y: 500)
      press(:up)
      expect(slide_indices).to eq([2, 0])
      expect(page.evaluate_script('scrollY')).to eq(300)

      # The table of contents still scrolls under a finger, but at its top a
      # swipe down doesn't pass on to the page. Padded, so the fixture's few
      # songs reach past the screen.
      page.execute_script("Reveal.slide(1); document.querySelector('#TOC nav ol').style.paddingBottom = '2000px'")
      expect(page).to have_css('#TOC.present')
      finger_swipe('#TOC nav li a', 200)
      finger_swipe('#TOC nav li a', -200)
      wait_for_js("document.getElementById('TOC').scrollTop > 0")
      expect(page.evaluate_script("document.getElementById('TOC').scrollTop")).to be > 0
      expect(page.evaluate_script('scrollY')).to eq(300)

      # So does the settings' font list, though its dialog has room to spare
      settings_screen('Schriften')
      expect(page.evaluate_script("document.querySelector('.settings-font-list').scrollTop")).to eq(0)
      finger_swipe('.settings-font-list', -150)
      wait_for_js("document.querySelector('.settings-font-list').scrollTop > 0")
      expect(page.evaluate_script("document.querySelector('.settings-font-list').scrollTop")).to be > 0
      expect(page.evaluate_script('scrollY')).to eq(300)
      press(:escape)
      expect(page).not_to have_visible('#fonts-modal')

      # A second press gives the room back
      press_vollbild
      expect(toggle_pressed).to eq('false')
      expect(page.evaluate_script("document.documentElement.classList.contains('fullscreen-runway')")).to be false
      expect(page.evaluate_script('scrollY')).to eq(0)
      expect(page).not_to have_visible('#fullscreen-runway')
      expect(bottom_gap('#open-settings')).to be_within(0.5).of(gear_gap)
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end

    it "on an iPhone held sideways, fits the 🎉 on the screen, and should it not fit after all, scrolls it in itself, not the page" do
      # An iPhone X held sideways: 812 × 375 with Safari's bars gone, less with them
      page.driver.browser.resize(width: 812, height: 325)
      visit "#{FixtureBuilder::URL_PATH}?runway#/2/2"
      wait_for_reveal
      press_vollbild
      expect(page).to have_visible('#fullscreen-runway')
      page.scroll_to(0, 300)
      page.driver.browser.resize(width: 812, height: 375)
      page.execute_script("window.dispatchEvent(new Event('resize'))")
      expect(page).to have_css('#runway-success-text', text: 'Gut gemacht!')
      wait_for_js("document.querySelector('.runway-tip-image').complete")
      expect(page.evaluate_script("document.querySelector('.runway-tip-image').complete")).to be true

      # All of it on one screen, the picture beside the text: below it, the 🎉
      # ran off the top and OK off the bottom, and a swipe couldn't reach them
      top_gap = ->(selector) { page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().top") }
      left_of = ->(selector) { page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().left") }
      aggregate_failures do
        expect(top_gap.('.runway-success-icon')).to be >= 0
        expect(bottom_gap('#runway-ok')).to be >= 0
        expect(left_of.('.runway-tip-image')).to be > page.evaluate_script("document.getElementById('runway-success-text').getBoundingClientRect().right")
      end

      # A larger text size doesn't fit. It starts at its top all the same, the
      # 🎉 in sight, and a finger scrolls it to OK. Past its top, a swipe down
      # doesn't pass on to the page, where it would bring Safari's bars back.
      page.execute_script("document.querySelector('.runway-success').style.fontSize = '2rem'")
      wait_for_js("document.querySelector('.runway-success').scrollHeight > innerHeight")
      expect(page.evaluate_script("document.querySelector('.runway-success').scrollHeight")).to be > page.evaluate_script('innerHeight')
      expect(top_gap.('.runway-success-icon')).to be >= 0
      expect(bottom_gap('#runway-ok')).to be < 0
      finger_swipe('.runway-success', 200)
      expect(page.evaluate_script('scrollY')).to eq(300)
      finger_swipe('.runway-success', -300)
      wait_for_js("document.querySelector('.runway-success').scrollTop > 0")
      expect(page.evaluate_script("document.querySelector('.runway-success').scrollTop")).to be > 0
      expect(page.evaluate_script('scrollY')).to eq(300)
      expect(bottom_gap('#runway-ok')).to be >= 0
      click_button('OK')
      expect(page).to have_css('#fullscreen-runway.runway-done', visible: :hidden)
      expect(page.evaluate_script('scrollY')).to eq(300)
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end

    it 'stays out of the way when the song book runs from the home screen, without any bars to hide' do
      # Below Capybara: iOS sets navigator.standalone before any script runs
      page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument',
                                       source: "Object.defineProperty(navigator, 'standalone', { value: true });")
      load_presentation
      expect(page).to have_css('#fullscreen-toggle', visible: :hidden)
      click_button('Einstellungen')
      within('#settings-modal') do
        expect(page).to have_button('Playlist')
        expect(page).to have_no_button('Vollbild')
      end
    end
  end

  # -----------------------------------------------------------------------
  # Multiplex
  # -----------------------------------------------------------------------
  describe 'multiplex' do
    describe 'logging in as host' do
      before { load_presentation }

      it 'the password makes this device host of a new session, kept in its storage across a reload, until 🏁' do
        open_live_scroll_dialog
        within('#multiplex-info-modal') do
          expect(page).to have_css('#multiplex-info-status', text: 'Keine Singrunde')
          # The badge's symbols are for the eye; read out, they were noise
          expect(page).to have_css('#multiplex-info-legend[aria-hidden="true"]', visible: :all)
          expect(page).to have_css('#multiplex-info-join', text: 'Scanne den QR-Code eines Gastgebers oder gib den Code der Singrunde ein')
          expect(page).to have_button('Mit Code beitreten')
          # A plain visitor has nothing to start, show or end
          expect(page).to have_no_button('Live-Scrollen starten', disabled: :all)
          expect(page).to have_no_button('QR-Code zeigen')
          expect(page).to have_no_button('Singrunde beenden')
          click_button('Als Gastgeber anmelden')
        end
        expect(page).to have_visible('#host-modal')
        expect(page).to have_css('#host-title', text: 'Als Gastgeber anmelden')
        expect(active_element_id).to eq('host-pw')
        backdrop_click('host-modal')
        expect(page).not_to have_visible('#host-modal')

        open_live_scroll_dialog
        within('#multiplex-info-modal') { click_button('Als Gastgeber anmelden') }
        within('#host-modal') do
          find('#host-pw').set('something')
          click_button('Abbrechen')
        end
        expect(page).not_to have_visible('#host-modal')
        expect(page.evaluate_script("document.getElementById('host-pw').value")).to be_empty

        open_live_scroll_dialog
        within('#multiplex-info-modal') { click_button('Als Gastgeber anmelden') }
        within('#host-modal') do
          find('#host-pw').set('wrongpassword')
          expect(page).to have_css('#host-message[role="status"]', text: 'Gib das Passwort ein')
          click_button('Weiter')
          expect(page).to have_css('#host-pw.shake')
          # In words too, seen and heard, not just the shake
          expect(page).to have_css('#host-message', text: 'Das Passwort stimmt nicht. Versuch es nochmals.')
          expect(page.evaluate_script("document.getElementById('host-pw').value")).to be_empty
        end
        expect(page).to have_visible('#host-modal')
        expect(session_secret).to be_nil # no session for a wrong password

        within('#host-modal') do
          find('#host-pw').set(page.evaluate_script("window.MULTIPLEX.password"))
          click_button('Weiter')
        end
        expect(page).not_to have_visible('#host-modal')
        expect(page).to have_css('#multiplex-toast.visible', text: 'Du bist jetzt Gastgeber')
        expect(page).to have_css('#multiplex-status', text: 'Du bist Gastgeber')
        # 🔥's name says what it is for, and the role in it
        expect(page).to have_css('#multiplex-status', text: 'Singrunde: Du bist Gastgeber', exact_text: true, visible: :all)
        expect(page).to have_css('#multiplex-status-button.multiplex-in-session') # 🔥 filled (night.css)
        # A fresh secret, generated here, is the session — kept on the device,
        # not in the address, and hashed into the relay channel. It is the
        # session's code too, short enough to type: 8 characters of Crockford's
        # base32, which leaves out I, L, O and U
        secret = session_secret
        expect(secret).to match(/\A[0-9A-HJKMNP-TV-Z]{8}\z/)
        expect(page.evaluate_script("window.MULTIPLEX.socketId")).to eq(Digest::SHA256.hexdigest(secret))
        expect(page.evaluate_script("location.search")).to eq('')
        # First, whose songs the evening has (the fixture names Gastgeber), and
        # the dialog says it is the host's to set. The QR code waits for it.
        expect(page).to have_visible('#gastgeber-modal')
        expect(page).to have_css('#gastgeber-info', text: 'Wer ist heute Abend dabei?')
        expect(page).not_to have_visible('#qr-modal')
        capture_qr_address
        within('#gastgeber-modal') { click_button('OK') }
        # Nobody is in the session yet: its QR code opens, for the guests to join
        expect(page).to have_visible('#qr-modal')
        expect(qr_address).to end_with("?live=#{secret}&qr=1")
        expect(page).to have_css('#qr-canvas:not([title]) img[alt="QR-Code zum Beitreten der Singrunde"]', visible: :all) # not its address, the secret read out
        expect(page).to have_css('#qr-info', text: 'Scanne den Code') # for those reading it off this screen
        expect(page).to have_css('#qr-code-line', text: "den Code eingeben: #{secret[0, 4]}-#{secret[4, 4]}")
        expect(page).to have_css('#qr-code-line svg.icon:has(use[href="#icon-campfire"]) + .visually-hidden', text: 'Lagerfeuer', visible: :all) # „Oder in 🔥 den Code eingeben"
        within('#qr-modal') { click_button('Schliessen') }
        open_live_scroll_dialog
        within('#multiplex-info-modal') do
          expect(page).to have_no_button('Mit Code beitreten') # in a session already
          expect(page).to have_button('Live-Scrollen starten', disabled: true) # the title slide is no song
          expect(page).to have_button('QR-Code zeigen')
          expect(page).to have_button('Singrunde beenden')
          expect(page).to have_no_css('#multiplex-info-join', visible: true)
          expect(page).to have_no_button('Als Gastgeber anmelden')
        end
        press(:escape)

        # A reload keeps the session and the role
        page.refresh
        wait_for_reveal
        expect(session_secret).to eq(secret)
        expect(page).to have_css('#multiplex-status', text: 'Du bist Gastgeber')

        # 🏁 leaves the session: the device forgets it, and with it what only a session offers
        open_live_scroll_dialog
        within('#multiplex-info-modal') { click_button('Singrunde beenden') }
        expect(page).to have_css('#multiplex-toast.visible', text: 'Die Singrunde ist beendet')
        expect(page).to have_no_css('#multiplex-status-button.multiplex-in-session')
        expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
        expect(session_secret).to be_nil
        open_live_scroll_dialog
        within('#multiplex-info-modal') { expect(page).to have_no_button('QR-Code zeigen') }
        press(:escape)

        # The password is asked once per device: the next login opens a new session straight away
        open_live_scroll_dialog
        within('#multiplex-info-modal') { click_button('Als Gastgeber anmelden') }
        expect(page).to have_css('#multiplex-status', text: 'Du bist Gastgeber')
        expect(page).not_to have_visible('#host-modal')
        expect(page).to have_visible('#gastgeber-modal') # again first,
        within('#gastgeber-modal') { click_button('OK') }
        expect(page).to have_visible('#qr-modal') # and then its QR code
        expect(session_secret).to match(/\A[0-9A-HJKMNP-TV-Z]{8}\z/)
        expect(session_secret).not_to eq(secret)
      end
    end

    describe '🚀 on a song only' do
      before do
        load_presentation
        log_in_as_host
      end

      it 'enables 🚀 only on a song — disabled, with the hint saying why, on the title, the TOC and the introduction' do
        live_disabled_at = lambda do |h|
          page.evaluate_script("Reveal.slide(#{h}, 0)")
          wait_for_js("Reveal.getIndices().h === #{h}")
          page.evaluate_script("document.getElementById('live-toggle').disabled")
        end

        wait_for_js("document.getElementById('live-toggle').disabled === true") # title slide on load
        open_live_scroll_dialog
        within('#multiplex-info-modal') do
          expect(page).to have_button('Live-Scrollen starten', disabled: true)
          expect(page).to have_css('#live-toggle-hint', text: 'nur auf einem Lied')
        end
        press(:escape)
        expect(live_disabled_at.call(1)).to be true  # TOC
        expect(live_disabled_at.call(2)).to be true  # Introduction (a stack; its slug sits on the first sub-slide)
        expect(live_disabled_at.call(3)).to be false # the first song
        open_live_scroll_dialog
        expect(page).to have_no_css('#live-toggle-hint', visible: true)
        press(:escape)
        expect(live_disabled_at.call(1)).to be true  # back off a song
      end
    end

    describe 'live sync' do
      after { Capybara.reset_sessions! }

      it 'self-scroll: the room is snapped and locked, vertical moves propagate, keys and swipes keep to the song, ending frees everyone, and the next live scroll takes them straight there' do
        secret = nil
        using_session(:presenter) do
          load_presentation
          log_in_as_host
          secret = session_secret
        end

        using_session(:client) do
          join_session(secret)
          expect(page).to have_css('section.deck-title-slide.present')
          expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv') # connected
        end

        using_session(:presenter) do
          page.evaluate_script("Reveal.slide(3, 0)") # the first song
          wait_for_js("Reveal.getIndices().h === 3")
          start_live(mode: :self)
          expect(page).to have_css('#live-toggle.live-active', text: /Live-Scrollen beenden/, visible: :all)
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst live')
          expect(page).to have_css('#multiplex-status-button.multiplex-driving')
          expect(page).not_to have_css('#multiplex-toast.visible', text: 'Es geht gleich los!') # the host announces to the room, not to itself
          # 📖 stays: it is the scroller's way on to the next song
          expect(page).to have_link('Inhaltsverzeichnis')
        end

        # The client is snapped on, told which song is coming via a toast, then locked
        using_session(:client) do
          wait_for_js("Reveal.getIndices().h === 3")
          song = page.evaluate_script("document.querySelectorAll('.slides > section')[3].querySelector('h1').textContent.trim()")
          expect(page).to have_css('#multiplex-toast.visible', text: 'Es geht gleich los!')
          expect(page).to have_css('#multiplex-toast.visible', text: song)
          expect(page).to have_no_css('#multiplex-toast [lang]') # the fixture's 74-75 is tagged Deutsch, the page's own

          expect(page).to have_css('#multiplex-status', text: 'Folgt')
          expect(page).to have_css('#multiplex-status-button.multiplex-following')
          expect(page).to have_css('#go-to-toc', visible: false)
          before = slide_indices
          press(:right)
          press(:space)
          sleep 0.3
          expect(slide_indices).to eq(before)
          expect(page).to have_no_css('.reveal .controls') # no chevrons either
        end

        # The presenter scrolls down within the song; the client follows
        using_session(:presenter) do
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 1")
        end
        using_session(:client) do
          wait_for_js("Reveal.getIndices().v === 1")
          expect(slide_indices).to eq([3, 1])
        end

        # Keys and swipes keep to the song — right does not leave it, even for
        # the presenter: it would take the room onto the next song's title
        using_session(:presenter) do
          find('body').send_keys(:right)
          sleep 0.3
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(3)

          # A horizontal swipe does nothing either — it used to navigate to the
          # neighbouring song and snap back to this one's title slide (v = 0).
          swipe(dx: -250, dy: 0)
          sleep 0.3
          expect(slide_indices).to eq([3, 1])

          # A vertical swipe still scrolls the song: the scroller needs it.
          # Right after the horizontal one, too: the guard used to swallow
          # that finger's pointerup, Reveal counted it as still down, and
          # took every later swipe for a two-finger pinch.
          swipe(dx: 0, dy: 250) # finger down → previous sub-slide
          wait_for_js("Reveal.getIndices().v === 0")
          expect(slide_indices).to eq([3, 0])

          # reveal.js binds Home to the first slide and End to the last one —
          # both used to reach the snap-back too, landing the presenter back on
          # v = 0 instead of leaving the scroll position alone (the snap-back
          # fired after the jump, not before it); they stay fully blocked, with
          # no vertical equivalent worth offering instead.
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 1")
          find('body').send_keys(:home)
          sleep 0.3
          expect(slide_indices).to eq([3, 1])
          find('body').send_keys(:end)
          sleep 0.3
          expect(slide_indices).to eq([3, 1])

          # Space/Shift+Space default to reveal.js's own next()/prev(), the
          # same escape-prone bindings as above — remapped to step within the
          # song instead, exactly like the (already safe) arrow keys.
          press(:space)
          wait_for_js("Reveal.getIndices().v === 2")
          expect(slide_indices).to eq([3, 2])
          press([:shift, :space])
          wait_for_js("Reveal.getIndices().v === 1")
          expect(slide_indices).to eq([3, 1])

          # No overview either, by Esc or O: it showed the neighbouring songs,
          # and a click on one jumped there and was snapped back. One key at a
          # time, since a second press would close what the first opened.
          press(:escape)
          expect(page).to have_no_css('.reveal.overview')
          press('o')
          expect(page).to have_no_css('.reveal.overview')
          expect(slide_indices).to eq([3, 1])
        end

        # The song book reopened mid-song restores the role on both sides,
        # from the device's storage (the address carries no session): no
        # password prompt again for the presenter, and no flash of free
        # navigation for the client while waiting for the next heartbeat to
        # re-establish it. The presenter comes back as a new tab would — the
        # home screen's app restarted, say: a plain address, and a new sender
        # id (sessionStorage is per tab), under which it names itself scroller
        # again, on the very sub-slide it had scrolled the room to: that is
        # stored too, since by now it may be songs past the one the live
        # scroll started on.
        using_session(:presenter) do
          page.execute_script("sessionStorage.clear()")
          visit FixtureBuilder::URL_PATH
          wait_for_reveal
          expect(page).to have_css('#live-toggle.live-active', text: /Live-Scrollen beenden/, visible: :all)
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst live')
          wait_for_js("Reveal.getIndices().h === 3 && Reveal.getIndices().v === 1")
          expect(slide_indices).to eq([3, 1])
          page.execute_script("window.MULTIPLEX.heartbeat = 200") # a new page: the spec's short heartbeat again
        end
        using_session(:client) do
          page.refresh
          wait_for_reveal
          expect(page).to have_css('#multiplex-status', text: 'Folgt')
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(3)
          before = slide_indices
          find('body').send_keys(:right) # still locked immediately, not just once the next heartbeat arrives
          sleep 0.3
          expect(slide_indices).to eq(before)
        end
        # And the room still follows the presenter under its new id
        using_session(:presenter) do
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 2")
          expect(slide_indices).to eq([3, 2])
        end
        using_session(:client) do
          wait_for_js("Reveal.getIndices().v === 2")
          expect(slide_indices).to eq([3, 2])
        end

        # Ending drops everyone back on the TOC, frees them, and shows the notice
        using_session(:presenter) do
          press_live('Live-Scrollen beenden')
          expect(page).to have_no_css('#live-toggle.live-active', visible: :all)
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du kannst jetzt wieder frei navigieren')
          wait_for_js("Reveal.getIndices().h === 1") # sent to the table of contents
          expect(slide_indices).to eq([1, 0])
          expect(page).to have_link('Inhaltsverzeichnis') # free again: 📖 is back
          expect(page).to have_no_css('#multiplex-status-button.multiplex-driving')
          expect(page).to have_css('#multiplex-status', text: 'Du bist Gastgeber') # still, for the next song
        end
        using_session(:client) do
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du kannst jetzt wieder frei navigieren')
          wait_for_js("Reveal.getIndices().h === 1") # every follower lands on the TOC too
          expect(slide_indices).to eq([1, 0])
          expect(page).to have_link('Inhaltsverzeichnis')
          expect(page).to have_no_css('#multiplex-status-button.multiplex-following')
          expect(page).to have_css('.reveal .controls') # the chevrons are back
          # free to browse again. press, not send_keys on body: that clicks the
          # middle of the page first, which on the TOC can be a song's link
          press(:right)
          wait_for_js("Reveal.getIndices().h === 2")
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(2)
          page.execute_script("window._visited = []; Reveal.on('slidechanged', function(e) { window._visited.push([e.indexh, e.indexv]); })")
        end

        # The next song: the room goes straight to it, not first back to [3, 1],
        # where the last one ended. The heartbeat is stretched far past every
        # wait below, so the live scroll's opening messages alone must get it there.
        using_session(:presenter) do
          page.execute_script("window.MULTIPLEX.heartbeat = 10000")
          page.evaluate_script("Reveal.slide(5, 0)") # I Have a Dream
          wait_for_js("Reveal.getIndices().h === 5")
          # Free again, the overview is back. Left open as the live scroll
          # starts, it closes: switched off while open, Reveal couldn't close it.
          # O, not Esc: until the focus has followed to the song's heading
          # (screen-reader.js) it is still on 🔥, where Esc hides its tooltip.
          press('o')
          expect(page).to have_css('.reveal.overview')
          start_live(mode: :self)
          expect(page).to have_no_css('.reveal.overview')
          expect(slide_indices).to eq([5, 0])
        end
        using_session(:client) do
          wait_for_js("Reveal.getIndices().h === 5")
          expect(slide_indices).to eq([5, 0])
          expect(page.evaluate_script("window._visited")).to eq([[5, 0]])
        end
      end

      it 'guest-scroll: the first volunteer leads the room, keeps to the song by keys, moves it on to the next song by 📖, is thanked when it starts and when it ends, scrolls the next live scroll unasked, and gives the scrolling up to whoever volunteers next' do
        secret = nil
        using_session(:presenter) do
          load_presentation
          log_in_as_host
          secret = session_secret
        end
        [:guest_a, :guest_b].each do |s|
          using_session(s) do
            join_session(secret)
            expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv') # connected
          end
        end

        using_session(:presenter) do
          page.evaluate_script("Reveal.slide(4, 0)") # Across the universe
          wait_for_js("Reveal.getIndices().h === 4")
          start_live(mode: :guest)
          expect(page).to have_css('#multiplex-status', text: 'Warte auf Gast …')
          expect(page).to have_css('#multiplex-status-button.multiplex-waiting')
          # The song's title in its own language, for a screen reader's voice
          expect(page).to have_css('#scroll-choice-song[lang="en"]', visible: :all)
        end

        [:guest_a, :guest_b].each do |s|
          using_session(s) do
            expect(page).to have_visible('#guest-invite-modal')
            expect(page).to have_css('#guest-invite-song[lang="en"]', text: 'Across the universe')
          end
        end

        using_session(:guest_a) do
          page.execute_script('window.MULTIPLEX.heartbeat = 300') # its beat, as it starts scrolling
          within('#guest-invite-modal') { click_button('Ja, ich scrolle') }
          wait_for_js("Reveal.getIndices().h === 4")
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst für alle')
          expect(page).to have_css('#multiplex-status-button.multiplex-driving')
          # Chosen as scroller: thanked for volunteering, not left to guess from the status line alone
          expect(page).to have_css('#multiplex-toast.visible', text: 'Danke für deine Bereitschaft! Lass uns gleich starten…')
          # It repeats where it is on every beat of its own, sitting still
          # too: started over by every word of the host's, which comes more
          # often, its beat never came, and the host took it for gone
          install_spy
          page.execute_script("window._states = 0; window._spy.on(window.MULTIPLEX.socketId, function (d) { if (d && d.type === 'state') window._states++; })")
          wait_for_js('window._states >= 3')
          expect(page.evaluate_script('window._states')).to be >= 3
          page.execute_script('window.MULTIPLEX.heartbeat = null')
        end

        using_session(:guest_b) do
          expect(page).not_to have_visible('#guest-invite-modal')
          wait_for_js("Reveal.getIndices().h === 4")
          expect(page).to have_css('#multiplex-status', text: 'Folgt')
          # Invited but never answered: told things are starting anyway, same as a decline would be
          expect(page).to have_css('#multiplex-toast.visible', text: 'Es geht gleich los!')
        end
        using_session(:presenter) do
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')
          # Handed to the guest: the presenter now follows too (ring, not dot)
          expect(page).to have_css('#multiplex-status-button.multiplex-following')
          # A quick heads-up that someone stepped up, instead of a silent status-line change
          expect(page).to have_css('#multiplex-toast.visible', text: 'Jemand hat sich bereit erklärt, es geht gleich los')
        end

        # The guest scrolls down; the whole room — the presenter included — follows
        using_session(:guest_a) do
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 1")
        end
        using_session(:guest_b) { wait_for_js("Reveal.getIndices().v === 1"); expect(slide_indices).to eq([4, 1]) }
        using_session(:presenter) { wait_for_js("Reveal.getIndices().v === 1"); expect(slide_indices).to eq([4, 1]) }

        # Keys keep the guest to the song too
        using_session(:guest_a) do
          find('body').send_keys(:right)
          sleep 0.3
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(4)
        end

        # A reload keeps the guest recognised as the same scroller — senderId
        # is stable across a reload, so the host's broadcast (still naming
        # that id) locks this tab back in immediately, not just a stray follower.
        # Only h is asserted: v depends on reveal.js's own debounced hash write.
        using_session(:guest_a) do
          page.refresh
          wait_for_reveal
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst für alle')
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(4)
          find('body').send_keys(:right) # still kept to the song right away
          sleep 0.3
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(4)
        end

        # The song is over, the guest scrolls on: 📖 takes it to the table of
        # contents, and the room with it, the host included
        using_session(:guest_a) do
          click_link 'Inhaltsverzeichnis'
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst für alle')
        end
        [:guest_b, :presenter].each do |s|
          using_session(s) do
            wait_for_js("Reveal.getIndices().h === 1")
            expect(slide_indices).to eq([1, 0])
            expect(page).to have_css('#go-to-toc', visible: false) # following, so no 📖 of their own
          end
        end
        # Off a song, 🚀 still ends live scrolling: on the TOC, on the way to the next song
        using_session(:presenter) do
          expect(page).to have_css('#live-toggle:not([disabled])', visible: :all)
          expect(page).to have_css('#live-toggle-hint[hidden]', visible: :all)
        end
        # A song there takes everyone on to it
        using_session(:guest_a) do
          click_link 'Imagine - John Lennon'
          wait_for_js("Reveal.getIndices().h === 6")
          expect(slide_indices).to eq([6, 0])
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 1")
        end
        using_session(:guest_b) { wait_for_js("Reveal.getIndices().h === 6 && Reveal.getIndices().v === 1"); expect(slide_indices).to eq([6, 1]) }
        using_session(:presenter) do
          wait_for_js("Reveal.getIndices().h === 6 && Reveal.getIndices().v === 1")
          expect(slide_indices).to eq([6, 1])
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')
        end
        # Reloaded, the guest is back on the new song, not on the one the live
        # scroll started on
        using_session(:guest_a) do
          page.refresh
          wait_for_reveal
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst für alle')
          wait_for_js("Reveal.getIndices().h === 6 && Reveal.getIndices().v === 1")
          expect(slide_indices).to eq([6, 1])
        end

        # Ending thanks the guest, frees the room, and sends everyone to the TOC
        using_session(:presenter) do
          press_live('Live-Scrollen beenden')
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])
        end
        using_session(:guest_a) do
          expect(page).to have_css('#multiplex-toast.visible', text: 'Vielen Dank fürs Scrollen!')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du kannst jetzt wieder frei navigieren')
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])
        end
        using_session(:guest_b) do
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du kannst jetzt wieder frei navigieren')
          expect(page).to have_no_css('#multiplex-toast', text: 'Vielen Dank fürs Scrollen!')
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])
        end

        # The guest keeps the scrolling until it gives it up: its footsteps
        # say so, top right, and the host's next live scroll starts with it
        # scrolling, nobody asked
        using_session(:guest_a) do
          expect(page).to have_button('Scrollen abgeben')
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst beim nächsten Lied')
        end
        using_session(:guest_b) { expect(page).to have_no_button('Scrollen abgeben') }
        using_session(:presenter) do
          open_live_scroll_dialog
          expect(page).to have_css('#live-delegate-hint', text: 'Es scrollt wieder der Gast')
          within('#multiplex-info-modal') { click_button('Schliessen') }
          page.evaluate_script("Reveal.slide(3, 0)") # 74-75
          wait_for_js("Reveal.getIndices().h === 3")
          press_live('Live-Scrollen starten')
          expect(page).not_to have_visible('#scroll-choice-modal')
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')
        end
        using_session(:guest_a) do
          wait_for_js("Reveal.getIndices().h === 3")
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst für alle')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du scrollst wieder für alle')
          expect(page).not_to have_visible('#guest-invite-modal')
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 1")
        end
        using_session(:guest_b) do
          expect(page).not_to have_visible('#guest-invite-modal')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Es geht gleich los!')
          wait_for_js("Reveal.getIndices().h === 3 && Reveal.getIndices().v === 1")
          expect(slide_indices).to eq([3, 1])
        end

        # Given up mid-song, once it has said so: the room is asked who takes
        # over, not the guest who gave it up, and whoever does goes on from
        # where the room was, however far it browsed meanwhile
        using_session(:guest_a) do
          click_button('Scrollen abgeben')
          within('#resign-modal') { click_button('Abgeben') }
          expect(page).to have_css('#multiplex-toast.visible', text: 'Danke fürs Scrollen!')
          expect(page).to have_no_button('Scrollen abgeben')
        end
        using_session(:presenter) do
          expect(page).to have_css('#multiplex-status', text: 'Warte auf Gast …')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Der Gast gibt das Scrollen ab')
        end
        using_session(:guest_b) do
          expect(page).to have_visible('#guest-invite-modal')
          expect(page).to have_css('#guest-invite-text', text: 'Wer gescrollt hat, gibt ab.')
        end
        # Not the guest who gave it up, once it has heard of the new live
        # scroll (who gave up rides with it)
        using_session(:guest_a) do
          heard = "(JSON.parse(localStorage.getItem('multiplex-session')).live || {}).leftBy"
          wait_for_js("!!#{heard}")
          expect(page.evaluate_script(heard)).not_to be_nil
          expect(page).not_to have_visible('#guest-invite-modal')
        end
        using_session(:guest_b) do
          page.evaluate_script("Reveal.slide(5, 0)")
          within('#guest-invite-modal') { click_button('Ja, ich scrolle') }
          wait_for_js("Reveal.getIndices().h === 3 && Reveal.getIndices().v === 1")
          expect(slide_indices).to eq([3, 1])
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst für alle')
          expect(page).to have_button('Scrollen abgeben')
        end
        using_session(:guest_a) do
          expect(page).to have_css('#multiplex-status', text: 'Folgt')
          expect(slide_indices).to eq([3, 1])
        end
      end

      it 'another device takes the host role over: the old host steps down but keeps scrolling, and the new host ends the song' do
        secret = nil
        using_session(:josua) do
          load_presentation
          log_in_as_host
          secret = session_secret
        end
        using_session(:monika) do
          join_session(secret)
          expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv') # connected
        end
        using_session(:josua) do
          page.evaluate_script("Reveal.slide(3, 0)")
          wait_for_js("Reveal.getIndices().h === 3")
          start_live(mode: :self)
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst live')
        end

        using_session(:monika) do
          expect(page).to have_css('#multiplex-status', text: 'Folgt')
          # Her phone's clock runs an hour behind Josua's. The takeover wins
          # all the same: its claim is above every claim heard in the session.
          page.execute_script("var realNow = Date.now; Date.now = function() { return realNow() - 3600000; };")
          log_in_as_host(label: 'Gastgeber übernehmen')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du bist jetzt Gastgeber')
          expect(session_secret).to eq(secret) # the same session, not a new one
          # The song carries on as it was: Josua still scrolls it
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')
          expect(page).to have_css('#live-toggle.live-active', text: /Live-Scrollen beenden/, visible: :all)
        end

        using_session(:josua) do
          expect(page).to have_css('#multiplex-toast.visible', text: 'Jemand anderes ist jetzt Gastgeber')
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst für alle')
          open_live_scroll_dialog
          within('#multiplex-info-modal') do
            expect(page).to have_no_button('Live-Scrollen beenden')
            expect(page).to have_no_button('Singrunde beenden')
            expect(page).to have_button('QR-Code zeigen') # still in the session
            expect(page).to have_button('Gastgeber übernehmen') # and may take it back
          end
          press(:escape)
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 1")
        end
        using_session(:monika) do
          wait_for_js("Reveal.getIndices().v === 1") # following Josua
          expect(slide_indices).to eq([3, 1])
          press_live('Live-Scrollen beenden')
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])
        end
        using_session(:josua) do
          expect(page).to have_css('#multiplex-toast.visible', text: 'Vielen Dank fürs Scrollen!')
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])
          expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv')
        end
      end

      it 'a guest joins by the code under the QR code, typed in any case and spacing; one that finds no session is let go again' do
        secret = code = nil
        using_session(:presenter) do
          load_presentation
          log_in_as_host
          secret = session_secret
          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('QR-Code zeigen') }
          code = find('#qr-code').text
          expect(code).to eq("#{secret[0, 4]}-#{secret[4, 4]}") # read out in two halves
          within('#qr-modal') { click_button('Schliessen') }
        end

        using_session(:guest) do
          load_presentation
          page.execute_script("window.MULTIPLEX.heartbeat = 200") # a code nobody answers is let go after three of them
          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Mit Code beitreten') }
          expect(page).to have_visible('#join-modal')
          expect(active_element_id).to eq('join-code')
          # Reveal listens on the document: Esc closes the dialog and opens no overview
          press(:escape)
          expect(page).not_to have_visible('#join-modal')
          expect(page.evaluate_script("Reveal.isOverview()")).to be false

          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Mit Code beitreten') }
          within('#join-modal') do
            # Not a code at all: said at once, and nothing tried
            find('#join-code').set('ABC')
            click_button('Beitreten')
            expect(page).to have_css('#join-code.shake')
            expect(page).to have_css('#join-info', text: 'Ein Code hat 8 Zeichen, Ziffern und Buchstaben.')

            # Lower case, a space and an O for a 0 make a code all the same (or
            # this would be the message above), but no session has this one:
            # the device is let go again once it has heard nothing
            find('#join-code').set('zzzz zzzo')
            click_button('Beitreten')
            expect(page).to have_css('#join-code[readonly]')
            expect(page).to have_css('#join-info', text: 'Keine Singrunde mit diesem Code gefunden. Stimmt er?')
            expect(page).to have_no_css('#join-code[readonly]')
          end
          expect(page).to have_visible('#join-modal') # for another try
          expect(page).to have_css('#multiplex-status', text: 'Singrunde starten', visible: :all)
          expect(session_secret).to be_nil

          # The host's code, typed as it may come: in, once the host is heard
          within('#join-modal') do
            find('#join-code').set(code.downcase.tr('-', ' '))
            click_button('Beitreten')
          end
          expect(page).to have_visible('#qr-modal')
          expect(page).not_to have_visible('#join-modal')
          expect(page).to have_css('#qr-title', text: 'Du bist dabei!')
          expect(page).to have_css('#qr-code', text: code) # for the next guests
          expect(session_secret).to eq(secret)
          expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv', visible: :all)
        end

        # Without a connection to the relay, a code can't be checked: it is let go too
        using_session(:offline) do
          load_presentation
          page.execute_script("window.MULTIPLEX.heartbeat = 200; window.MULTIPLEX.url = 'http://127.0.0.1:9'") # nothing listens there
          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Mit Code beitreten') }
          within('#join-modal') do
            find('#join-code').set(code)
            click_button('Beitreten')
            expect(page).to have_css('#join-info', text: 'Keine Verbindung. Versuch es nochmals, sobald du Netz hast.')
          end
          expect(session_secret).to be_nil
        end
      end

      it 'keeps two sessions apart and a plain visitor out of both; 🏁 sends a session home, 🚪 lets a guest out' do
        secret_a = secret_b = nil
        using_session(:host_a) do
          load_presentation
          log_in_as_host
          secret_a = session_secret
        end
        using_session(:host_b) do
          load_presentation
          log_in_as_host
          secret_b = session_secret
        end
        expect(secret_b).not_to eq(secret_a)
        using_session(:client_a) do
          join_session(secret_a)
          expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv') # connected
        end
        using_session(:client_b) do
          join_session(secret_b)
          expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv')
        end
        using_session(:visitor) do
          load_presentation
          expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
        end

        using_session(:host_b) do
          page.evaluate_script("Reveal.slide(4, 0)")
          wait_for_js("Reveal.getIndices().h === 4")
          start_live(mode: :self)
        end
        # The control: B's own client follows. By then A's would have too.
        using_session(:client_b) do
          wait_for_js("Reveal.getIndices().h === 4")
          expect(page).to have_css('#multiplex-status', text: 'Folgt')
        end
        using_session(:client_a) do
          expect(slide_indices).to eq([0, 0])
          expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv')
        end
        using_session(:visitor) { expect(slide_indices).to eq([0, 0]) }
        using_session(:host_a) do
          # Not stepped down by a host of another session
          expect(page).to have_css('#multiplex-status', text: 'Du bist Gastgeber')
          page.evaluate_script("Reveal.slide(3, 0)")
          wait_for_js("Reveal.getIndices().h === 3")
          start_live(mode: :self)
          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Singrunde beenden') }
          expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
        end
        # Ending a session mid-song frees its devices, takes them to the TOC
        # and out of the session: the address loses ?live=
        using_session(:client_a) do
          expect(page).to have_css('#multiplex-toast.visible', text: 'Die Singrunde ist beendet')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du kannst jetzt wieder frei navigieren')
          expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
          expect(session_secret).to be_nil
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])
        end
        using_session(:client_b) do
          expect(page).to have_css('#multiplex-status', text: 'Folgt') # the other session runs on
          expect(session_secret).to eq(secret_b)

          # A guest may leave of its own accord, even mid-song: free where it stands
          open_live_scroll_dialog
          within('#multiplex-info-modal') do
            expect(page).to have_no_button('Singrunde beenden') # the host's
            click_button('Singrunde verlassen')
          end
          expect(page).to have_css('#multiplex-toast.visible', text: 'Du hast die Singrunde verlassen')
          expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
          expect(session_secret).to be_nil
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(4)
          press(:right)
          wait_for_js("Reveal.getIndices().h === 5")
          expect(page.evaluate_script("Reveal.getIndices().h")).to eq(5)
          # And stays out, across a reload too
          page.refresh
          wait_for_reveal
          expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
        end
        using_session(:host_b) do
          open_live_scroll_dialog
          within('#multiplex-info-modal') { expect(page).to have_no_button('Singrunde verlassen') } # the host ends it instead
        end
      end

      # The fixture's Gastgeber: Josua = {74-75, Across}, Monika = {Across,
      # I Have a Dream}, Daniel = {Imagine, Riptide}.
      it 'the host picks whose songs the evening has, at login, and every list in the session shows only those' do
        button = '#toc-filter-gastgeber-open'

        secret = nil
        using_session(:presenter) do
          load_presentation
          # Logging in asks who is present, in the dialog that opens right away
          log_in_as_host(only: ['Daniel'])
          secret = session_secret
          click_link 'Inhaltsverzeichnis'
          expect(page).to have_css('#TOC.present')
          wait_for_js("document.querySelectorAll('#TOC nav li:not(.toc-hidden)').length === 2")
          expect(toc_entries).to eq(['Imagine - John Lennon', 'Riptide - Vance Joy'])
          expect(page).to have_css(button, text: 'Lieder von: Daniel')
        end

        using_session(:guest) do
          join_session(secret)
          click_link 'Inhaltsverzeichnis'
          expect(page).to have_css('#TOC.present')
          # The host's choice arrives with its heartbeat, and is not the guest's to change
          expect(page).to have_css(button, text: 'Lieder von: Daniel')
          expect(toc_entries).to eq(['Imagine - John Lennon', 'Riptide - Vance Joy'])
          click_button('Lieder von')
          within('#gastgeber-modal') do
            expect(page).to have_css('#gastgeber-info', text: 'Der Gastgeber wählt für alle')
            expect(page).to have_checked_field('Daniel', disabled: true)
            expect(page).to have_unchecked_field('Monika', disabled: true)
            click_button('OK')
          end
        end

        using_session(:presenter) do
          click_button('Lieder von')
          within('#gastgeber-modal') do
            check 'Monika'
            click_button('OK')
          end
        end
        using_session(:guest) do
          expect(page).to have_css(button, text: 'Lieder von: Daniel, Monika')
          expect(toc_entries).to contain_exactly(
            'Across the universe - Beatles', 'I Have a Dream - ABBA', 'Imagine - John Lennon', 'Riptide - Vance Joy'
          )
        end

        # The host keeps it across a reload: it never hears its own heartbeat,
        # so it has it from its storage alone — without it, its next beat
        # would clear every list in the session. (Which slide the reload lands
        # on depends on Reveal's hash write, up to a second behind the jump to
        # the table of contents, so jump again.)
        using_session(:presenter) do
          page.refresh
          wait_for_reveal
          click_link 'Inhaltsverzeichnis'
          expect(page).to have_css('#TOC.present')
          expect(page).to have_css(button, text: 'Lieder von: Daniel, Monika')
          click_button('Lieder von')
          within('#gastgeber-modal') do
            expect(page).to have_checked_field('Daniel')
            expect(page).to have_checked_field('Monika')
            expect(page).to have_unchecked_field('Josua')
            check 'Josua'
            click_button('OK')
          end
        end
        using_session(:guest) do
          expect(page).to have_css(button, text: 'Lieder von: Alle') # all of them: no filter, 74-75 is back
          expect(toc_entries.size).to eq(5)

          # Out of the session, the checkboxes are a filter of the guest's own again, all checked
          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Singrunde verlassen') }
          expect(page).to have_css(button, text: 'Lieder von: Alle')
          click_button('Lieder von')
          within('#gastgeber-modal') do
            expect(page).to have_css('#gastgeber-info', text: 'Zeigt die Lieder der angehakten Gastgeber')
            expect(page).to have_checked_field('Josua')
            expect(page).to have_no_css('input[disabled]')
            click_button('OK')
          end
          expect(toc_entries.size).to eq(5)
        end
      end

      # The fixture's tags: 74-75 is Deutsch/Rock (Josua's), Across the
      # universe and I Have a Dream Englisch/Pop (Josua's and Monika's),
      # Imagine Englisch/Pop and Riptide Englisch/Mantra (Daniel's).
      it 'the host filters Sprache and Genre for the whole session too; the guests filter only where the host has not' do
        button = '#toc-filter-gastgeber-open'

        secret = nil
        using_session(:presenter) do
          load_presentation
          log_in_as_host(only: ['Josua', 'Monika'])
          secret = session_secret
          click_link 'Inhaltsverzeichnis'
          expect(page).to have_css('#TOC.present')
          select 'Englisch', from: 'Sprache'
          expect(toc_entries).to eq(['Across the universe - Beatles', 'I Have a Dream - ABBA'])
        end

        using_session(:guest) do
          join_session(secret)
          click_link 'Inhaltsverzeichnis'
          expect(page).to have_css('#TOC.present')
          # The host's Sprache arrives with its heartbeat, and is not the guest's to change
          expect(page).to have_select('Sprache', selected: 'Englisch', disabled: true)
          expect(toc_entries).to eq(['Across the universe - Beatles', 'I Have a Dream - ABBA'])
          # The Genre the host left at „Alle" is the guest's own, on top of it
          select 'Rock', from: 'Genre'
          expect(page).to have_css('#toc-filter-empty', text: 'Keine Ergebnisse')
          click_button 'Zurücksetzen' # the guest's own, not the host's
          expect(page).to have_select('Genre', selected: 'Alle', disabled: false)
          expect(page).to have_select('Sprache', selected: 'Englisch', disabled: true)
          select 'Pop', from: 'Genre'
        end

        # The host's next change, and the heartbeats after it, leave the guest's own as it is
        using_session(:presenter) do
          click_button('Lieder von')
          within('#gastgeber-modal') do
            uncheck 'Monika'
            click_button('OK')
          end
        end
        using_session(:guest) do
          expect(page).to have_css(button, text: 'Lieder von: Josua')
          expect(page).to have_select('Genre', selected: 'Pop', disabled: false)
          expect(toc_entries).to eq(['Across the universe - Beatles'])
        end

        # A Genre the host picks too is the host's; a reload keeps both, from
        # the host's storage alone (it never hears its own heartbeat)
        using_session(:presenter) do
          select 'Deutsch', from: 'Sprache'
          select 'Rock', from: 'Genre'
          page.refresh
          wait_for_reveal
          click_link 'Inhaltsverzeichnis'
          expect(page).to have_css('#TOC.present')
          expect(page).to have_select('Sprache', selected: 'Deutsch', disabled: false)
          expect(page).to have_select('Genre', selected: 'Rock', disabled: false)
        end
        using_session(:guest) do
          expect(page).to have_select('Sprache', selected: 'Deutsch', disabled: true)
          expect(page).to have_select('Genre', selected: 'Rock', disabled: true)
          expect(page).to have_button('Zurücksetzen', disabled: true) # nothing is left that is the guest's
          expect(toc_entries).to eq(['74-75 - The Connells'])
        end

        # The host's „Zurücksetzen" lets go of Sprache and Genre, for everyone, and not of whose songs the evening has
        using_session(:presenter) do
          click_button 'Zurücksetzen'
          expect(page).to have_css(button, text: 'Lieder von: Josua')
        end
        using_session(:guest) do
          expect(page).to have_select('Sprache', selected: 'Alle', disabled: false)
          expect(page).to have_select('Genre', selected: 'Alle', disabled: false)
          # The guest's own again, and nothing picked in either: nothing to reset
          expect(page).to have_button('Zurücksetzen', disabled: true)
          expect(page).to have_css(button, text: 'Lieder von: Josua')
          expect(toc_entries).to eq(['74-75 - The Connells', 'Across the universe - Beatles'])
        end

        # Taken over, the filter goes along with the role
        using_session(:presenter) { select 'Pop', from: 'Genre' }
        using_session(:guest) do
          expect(page).to have_select('Genre', selected: 'Pop', disabled: true)
          log_in_as_host(label: 'Gastgeber übernehmen')
          expect(page).to have_select('Genre', selected: 'Pop', disabled: false)
          select 'Rock', from: 'Genre'
          expect(toc_entries).to eq(['74-75 - The Connells'])
        end
        using_session(:presenter) do
          expect(page).to have_css('#multiplex-toast.visible', text: 'Jemand anderes ist jetzt Gastgeber')
          expect(page).to have_select('Genre', selected: 'Rock', disabled: true)
          expect(page).to have_select('Sprache', selected: 'Alle', disabled: false)

          # Out of the session, the filter is one's own again, and nothing is filtered
          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Singrunde verlassen') }
          expect(page).to have_select('Sprache', selected: 'Alle', disabled: false)
          expect(page).to have_select('Genre', selected: 'Alle', disabled: false)
          expect(toc_entries.size).to eq(5)
        end
      end

      it 'a guest who volunteers but loses the race is told someone else is already scrolling' do
        using_session(:guest) do
          join_session('spec-race')
          page.evaluate_script("Reveal.slide(4, 0)") # Across the universe
          wait_for_js("Reveal.getIndices().h === 4")
          install_spy
          spy_send_host({ id: 'spy-1', song: 4, songTitle: 'Across the universe', mode: 'guest', scrollerId: nil }, fresh: true)
          expect(page).to have_visible('#guest-invite-modal')

          within('#guest-invite-modal') { click_button('Ja, ich scrolle') }
          expect(page).not_to have_visible('#guest-invite-modal')

          spy_send_host({ id: 'spy-1', song: 4, songTitle: 'Across the universe', mode: 'guest', scrollerId: 'someone-else' })
          expect(page).to have_css('#multiplex-toast.visible', text: 'Oh, das wäre nett gewesen – aber jemand anderes scrollt bereits!')
          expect(page).to have_css('#multiplex-status', text: 'Folgt') # the room still runs; this guest just isn't the one scrolling
        end
      end

      it 'the host stays in the live scroll after handing off, before the guest has sent any state' do
        using_session(:presenter) do
          load_presentation
          log_in_as_host(heartbeat: 3000)
          page.evaluate_script("Reveal.slide(4, 0)") # Across the universe
          wait_for_js("Reveal.getIndices().h === 4")
          install_phantom_guest
          wait_for_js("window._phantom && window._phantom.connected")

          start_live(mode: :guest)
          expect(page).to have_css('#multiplex-status', text: 'Warte auf Gast …')

          # The guest takes over but sends no state yet. The host becomes a
          # follower and must stay in the live scroll — it used to free itself
          # at the next release tick, because at hand-off its own lastSessionAt
          # was still 0.
          wait_for_js("window._phantom.liveId !== null")
          page.execute_script("window._phantomVolunteer()")
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')
          sleep 0.8 # well past the 500ms release-checker tick
          expect(page).to have_css('#live-toggle.live-active', visible: :all)
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')
        end
      end

      it 'the host keeps the ability to end the live scroll even if the guest it handed off to goes silent for a while' do
        using_session(:presenter) do
          load_presentation
          # heartbeat: 300, not the usual fast 100/200ms other specs use: the
          # release-checker ticks on a fixed 500ms, independent of cfg.heartbeat
          # (see body-controls.html) — a staleness threshold shorter than that
          # tick (3 * 100 = 300ms < 500ms) can never be observed as "fresh"
          # again, since by the time the next tick runs more than 300ms has
          # always already passed. 3 * 300 = 900ms comfortably clears it.
          log_in_as_host(heartbeat: 300)
          page.evaluate_script("Reveal.slide(4, 0)") # Across the universe
          wait_for_js("Reveal.getIndices().h === 4")
          install_phantom_guest
          wait_for_js("window._phantom && window._phantom.connected")

          start_live(mode: :guest)
          wait_for_js("window._phantom.liveId !== null")
          page.execute_script("window._phantomVolunteer()")
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')

          # The phantom guest never sends any state at all. Past three missed
          # heartbeats (900ms here) an ordinary follower frees itself — and
          # before the host was exempted from that, so did the host: the ❌
          # vanished and 🚀 reverted to "Live-Scrollen starten", even though
          # the guest — and everyone else still locked to it — carried on
          # regardless. A flaky connection to the guest must not cost the
          # host its own ability to end the live scroll.
          sleep 1.1
          expect(page).to have_css('#live-toggle.live-active', text: /Live-Scrollen beenden/, visible: :all)
          # Told why the view has stopped moving, instead of silently wondering
          expect(page).to have_css('#multiplex-toast.visible',
            text: 'Keine Rückmeldung mehr vom scrollenden Gerät – du kannst das Live-Scrollen bei Bedarf beenden')

          # The guest comes back: told so, once
          page.execute_script("window._phantomState()")
          expect(page).to have_css('#multiplex-toast.visible', text: 'Das scrollende Gerät ist wieder verbunden')

          press_live('Live-Scrollen beenden')
          expect(page).to have_no_css('#live-toggle.live-active', visible: :all)
          wait_for_js("Reveal.getIndices().h === 1")
          expect(slide_indices).to eq([1, 0])

          # It keeps the scrolling: the next live scroll starts with it,
          # nobody asked. Silent again, it keeps it no more once the host has
          # ended that one: the next one asks again. Unheard for three of the
          # guest's own heartbeats, shortened here like the host's
          page.execute_script('window.MULTIPLEX.delegateGone = 900')
          page.evaluate_script("Reveal.slide(4, 0)")
          wait_for_js("Reveal.getIndices().h === 4")
          press_live('Live-Scrollen starten')
          expect(page).not_to have_visible('#scroll-choice-modal')
          expect(page).to have_css('#multiplex-status', text: 'Gast scrollt')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Keine Rückmeldung mehr vom scrollenden Gerät')
          press_live('Live-Scrollen beenden')
          expect(page).to have_no_css('#live-toggle.live-active', visible: :all)
          page.evaluate_script("Reveal.slide(4, 0)")
          wait_for_js("Reveal.getIndices().h === 4")
          press_live('Live-Scrollen starten')
          expect(page).to have_visible('#scroll-choice-modal')
        end
      end

      it 'shows a toast when the connection drops and when it comes back, on top of the persistent status line' do
        using_session(:presenter) do
          load_presentation
          log_in_as_host

          # window.MULTIPLEX.socket is a seam for exactly this: Chrome's CDP
          # offline emulation does not reliably sever an already-open
          # WebSocket, so the only way to simulate a real drop here is to
          # disconnect the actual socket the page is using. In a session,
          # whether or not a song is live-scrolled: a screen reader hears of
          # it only from the toast
          page.execute_script("window.MULTIPLEX.socket.disconnect()")
          expect(page).to have_css('#multiplex-toast.visible', text: 'Verbindung verloren')
          page.execute_script("window.MULTIPLEX.socket.connect()")
          expect(page).to have_css('#multiplex-toast.visible', text: 'Wieder verbunden')

          page.evaluate_script("Reveal.slide(3, 0)")
          wait_for_js("Reveal.getIndices().h === 3")
          start_live(mode: :self)
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst live')

          page.execute_script("window.MULTIPLEX.socket.disconnect()")
          expect(page).to have_css('#multiplex-status', text: 'Keine Verbindung')
          expect(page).to have_css('#multiplex-status-button.multiplex-disconnected')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Verbindung verloren')

          page.execute_script("window.MULTIPLEX.socket.connect()")
          expect(page).to have_css('#multiplex-status', text: 'Du scrollst live')
          expect(page).to have_no_css('#multiplex-status-button.multiplex-disconnected')
          expect(page).to have_css('#multiplex-toast.visible', text: 'Wieder verbunden')

          # Leaving the session closes the socket a moment later (1.2 s), which
          # is no lost connection
          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Singrunde beenden') }
          expect(page).to have_css('#multiplex-toast.visible', text: 'Die Singrunde ist beendet')
          wait_for_js('!window.MULTIPLEX.socket.connected', timeout: 3)
          expect(page.evaluate_script('window.MULTIPLEX.socket.connected')).to be false
          expect(page).to have_no_css('#multiplex-toast', text: 'Verbindung verloren', visible: :all)
        end
      end

      it 'repeats the end of a live scroll on every heartbeat, and the end of the session twice more, so one dropped packet strands nobody' do
        using_session(:presenter) do
          load_presentation
          log_in_as_host
          page.evaluate_script("Reveal.slide(4, 0)") # Across the universe
          wait_for_js("Reveal.getIndices().h === 4")
          start_live(mode: :self)
          install_spy
          page.execute_script(<<~JS)
            window._liveEnded = 0;
            window._sessionEnded = 0;
            window._spy.on(window.MULTIPLEX.socketId, function(data) {
              if (data && data.type === 'host' && data.live === null) window._liveEnded++;
              if (data && data.type === 'end') window._sessionEnded++;
            });
          JS

          press_live('Live-Scrollen beenden')
          wait_for_js("window._liveEnded >= 3") # the heartbeat is 200ms here
          expect(page.evaluate_script('window._liveEnded')).to be >= 3

          open_live_scroll_dialog
          within('#multiplex-info-modal') { click_button('Singrunde beenden') }
          wait_for_js("window._sessionEnded >= 3") # now, and again over the next second
          expect(page.evaluate_script('window._sessionEnded')).to be >= 3
        end
      end

      it 'a device that joins mid-song follows straight away, without an invite' do
        secret = nil
        using_session(:presenter) do
          load_presentation
          log_in_as_host
          secret = session_secret
          page.evaluate_script("Reveal.slide(5, 0)") # I Have a Dream
          wait_for_js("Reveal.getIndices().h === 5")
          start_live(mode: :self)
          find('body').send_keys(:down)
          wait_for_js("Reveal.getIndices().v === 1")
        end

        using_session(:latecomer) do
          join_session(secret)
          wait_for_js("Reveal.getIndices().h === 5 && Reveal.getIndices().v === 1", timeout: 5)
          expect(slide_indices).to eq([5, 1])
          expect(page).not_to have_visible('#guest-invite-modal')
          expect(page).not_to have_css('#multiplex-toast.visible', text: 'Es geht gleich los!') # joined mid-song: no announcement
          expect(page).to have_css('#multiplex-status', text: 'Folgt')
        end
      end

    end

    describe 'multiplex status dialog' do
      before { load_presentation }

      it 'opens with the current status, and closes on Esc, close button and outside click' do
        expect(page).not_to have_visible('#multiplex-info-modal')
        expect(page).to have_css('#multiplex-status-button[aria-haspopup="dialog"]')

        find('#multiplex-status-button').click
        expect(page).to have_visible('#multiplex-info-modal')
        expect(active_element_id).to eq('multiplex-info-title')
        expect(page).to have_css('#multiplex-info-status', text: 'Keine Singrunde')
        within('#multiplex-info-modal') do # outside a session, only the way in
          expect(page).to have_button('Als Gastgeber anmelden')
          expect(page).to have_no_button('QR-Code zeigen')
        end

        # Reveal listens on the document: nothing pressed inside the dialog reaches it
        before = slide_indices
        press(:right)
        expect(slide_indices).to eq(before)
        press(:escape)
        expect(page).not_to have_visible('#multiplex-info-modal')
        expect(page.evaluate_script("Reveal.isOverview()")).to be false
        expect(active_element_id).to eq('multiplex-status-button')

        find('#multiplex-status-button').click
        click_button('Schliessen')
        expect(page).not_to have_visible('#multiplex-info-modal')

        find('#multiplex-status-button').click
        expect(page).to have_visible('#multiplex-info-modal')
        backdrop_click('multiplex-info-modal')
        expect(page).not_to have_visible('#multiplex-info-modal')
      end
    end

    describe 'QR modal' do
      # The control tooltips only show on a hover-capable pointer:
      # body-controls.html gates them on matchMedia('(hover: hover)'). Headless
      # Chrome on the Linux runner reports that false (and CDP cannot emulate the
      # hover media feature), so simulate a mouse by making matchMedia report it,
      # injected before the page's own scripts capture the query.
      before do
        page.driver.browser.page.command(
          'Page.addScriptToEvaluateOnNewDocument',
          source: <<~JS
            (function () {
              var orig = window.matchMedia.bind(window);
              window.matchMedia = function (q) {
                var mql = orig(q);
                if (q.indexOf('hover: hover') !== -1) {
                  Object.defineProperty(mql, 'matches', { configurable: true, get: function () { return true; } });
                }
                return mql;
              };
            })();
          JS
        )
      end
      before { join_session('spec-qr') } # anyone in a session may show its code, not only the host

      # 🔗 sits in the 🔥 dialog, which closes as the QR opens
      def open_qr
        open_live_scroll_dialog
        within('#multiplex-info-modal') { click_button('QR-Code zeigen') }
        expect(page).not_to have_visible('#multiplex-info-modal')
      end

      it 'carries the session, keeps the keys to itself, and closes on Esc, close button and outside click' do
        expect(page).not_to have_visible('#qr-modal')
        expect(page).to have_css('#show-qr[aria-haspopup="dialog"]', visible: :all)
        # A corner button's label is its tooltip, on hover
        expect(tooltip_shown?('multiplex-status-button')).to be false
        find('#multiplex-status-button').hover
        expect(tooltip_shown?('multiplex-status-button')).to be true

        capture_qr_address
        open_qr
        expect(page).to have_visible('#qr-modal')
        expect(active_element_id).to eq('qr-title')
        expect(page).to have_css('#qr-title', text: 'Liederbuch öffnen')
        expect(page).to have_css('#qr-info', text: 'Scanne den Code, um die Liedtexte auf deinem Gerät mitzuverfolgen.')
        # Whoever scans it is in the session, and shows their own code right away
        expect(qr_address).to end_with('?live=spec-qr&qr=1')
        expect(page).to have_css('#qr-canvas:not([title]) img[alt="QR-Code zum Beitreten der Singrunde"]', visible: :all) # not its address, the secret read out
        # A secret from before the codes (this one isn't one either) has no code to type
        expect(page).to have_css('#qr-code-line', visible: :hidden)

        # Wide viewports (this spec's default window is 1280x800, past the
        # 769px breakpoint night.css switches on): the QR sits beside the text
        # and the close button, not stacked below them where a tall dialog
        # could clip against a short viewport.
        wide = page.evaluate_script(<<~JS)
          (function() {
            function r(sel) { return document.querySelector(sel).getBoundingClientRect(); }
            var box = r('.modal-box-qr'), text = r('.qr-text'), canvas = r('#qr-canvas'), close = r('#qr-close');
            return [box.right, text.right, canvas.left, close.right, window.innerWidth];
          })();
        JS
        box_right, text_right, canvas_left, close_right, viewport_width = wide
        expect(canvas_left).to be >= text_right
        expect(canvas_left).to be >= close_right
        expect(box_right).to be <= viewport_width

        # Narrower than that breakpoint: back to the original stacked order —
        # text, then the QR, then the close button — instead of side by side.
        begin
          page.driver.browser.resize(width: 375, height: 812)
          wait_for_js("getComputedStyle(document.querySelector('.modal-box-qr')).display !== 'grid'")
          narrow = page.evaluate_script(<<~JS)
            (function() {
              function r(sel) { return document.querySelector(sel).getBoundingClientRect(); }
              var text = r('.qr-text'), canvas = r('#qr-canvas'), close = r('#qr-close');
              return [text.bottom, canvas.top, canvas.bottom, close.top];
            })();
          JS
          text_bottom, canvas_top, canvas_bottom, close_top = narrow
          expect(canvas_top).to be >= text_bottom
          expect(close_top).to be >= canvas_bottom
        ensure
          page.driver.browser.resize(width: 1280, height: 800)
        end

        # Reveal listens on the document: nothing pressed inside the dialog reaches it
        before = slide_indices
        press(:right)
        expect(slide_indices).to eq(before)
        press(:escape)
        expect(page).not_to have_visible('#qr-modal')
        expect(page.evaluate_script("Reveal.isOverview()")).to be false
        expect(active_element_id).to eq('multiplex-status-button') # back where the way in began

        open_qr
        within(find('#qr-modal', visible: :all)) { click_button('Schliessen') }
        expect(page).not_to have_visible('#qr-modal')

        open_qr
        expect(page).to have_visible('#qr-modal')
        backdrop_click('qr-modal')
        expect(page).not_to have_visible('#qr-modal')
      end
    end

    describe 'QR modal, joined via a scanned code' do
      it 'shows its own QR right away, keeps the session on the device instead of the address, and forgets it after twelve silent hours' do
        # Every address written, from the very start of the page
        page.driver.browser.page.command('Page.addScriptToEvaluateOnNewDocument', source: <<~'JS')
          window._addresses = [];
          var replaceState = history.replaceState.bind(history);
          history.replaceState = function(state, title, url) {
            window._addresses.push(String(url));
            return replaceState(state, title, url);
          };
        JS
        visit FixtureBuilder::URL_PATH + '?live=spec-qr&qr=1'
        wait_for_reveal
        # Reveal writes the address itself, at most once a second, and a write
        # it deferred carries the query string of the moment it was asked
        # for: had it ever seen ?live=, it could put it back a second after it
        # was dropped — and after „Singrunde verlassen", a reload joined again.
        # So ?live= is gone before Reveal starts, and no write carries it.
        expect(page.evaluate_script("window._addresses.length")).to be > 0 # Reveal's own, at least
        expect(page.evaluate_script("window._addresses.filter(function(a) { return /[?&]live=/.test(a); })")).to eq([])
        expect(page).to have_visible('#qr-modal')
        expect(active_element_id).to eq('qr-title')
        # Told why a code pops up: it is for the next guests to scan
        expect(page).to have_css('#qr-title', text: 'Du bist dabei!')
        expect(page).to have_css('#qr-info', text: 'Lass weitere Gäste diesen QR-Code scannen, damit auch sie mitlesen können.')
        # The session and the marker go into the freshly generated code (so
        # the chain of scans keeps going; checked below, through 🔗, which
        # draws the same), but are removed from the address bar itself: the
        # session is in the device's storage now.
        expect(page).to have_css('#qr-canvas:not([title]) img[alt="QR-Code zum Beitreten der Singrunde"]', visible: :all) # not its address, the secret read out
        expect(page.evaluate_script('window.location.search')).to eq('')
        expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv') # in the session
        expect(session_secret).to eq('spec-qr')

        # Shown later through 🔗, it is the usual code again, for those reading it off this screen
        within('#qr-modal') { click_button('Schliessen') }
        capture_qr_address
        open_live_scroll_dialog
        within('#multiplex-info-modal') { click_button('QR-Code zeigen') }
        expect(page).to have_css('#qr-title', text: 'Liederbuch öffnen')
        expect(qr_address).to end_with('?live=spec-qr&qr=1')
        expect(page).to have_css('#qr-info', text: 'Scanne den Code')
        within('#qr-modal') { click_button('Schliessen') }

        # Nobody hosts this one, so nothing keeps it alive: eleven hours since
        # it was last heard of, it is still this evening's…
        age = ->(hours) { page.execute_script(<<~JS) }
          var s = JSON.parse(localStorage.getItem('multiplex-session'));
          s.seenAt = Date.now() - #{hours} * 3600 * 1000;
          localStorage.setItem('multiplex-session', JSON.stringify(s));
        JS
        age.call(11)
        page.refresh
        wait_for_reveal
        expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv')
        # …thirteen hours, and it is a past evening, forgotten
        age.call(13)
        page.refresh
        wait_for_reveal
        expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
        expect(session_secret).to be_nil
      end
    end

  end
end
