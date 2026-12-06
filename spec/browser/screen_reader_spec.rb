require 'capybara/rspec'

# What a screen reader is given to work with (style/screen-reader.js, the
# chevrons' rules in style/night.css, the TOC's heading in
# lib/build_helpers.rb): a deck that is no role="application", the focus on
# each new slide's heading, and Reveal's chevrons named and within reach
# wherever they are the only way to page. No screen reader runs here: these
# examples pin the roles, the names and where the focus is. How that sounds
# with VoiceOver and TalkBack is tried on a phone. See
# decisions/2026-11-29-a-screen-reader-reads-a-slide-from-its-heading.md.
RSpec.describe 'Screen readers', :js, type: :feature do
  before(:all) do
    FixtureBuilder.build!
    FileServer.start
    MultiplexServer.start
    Capybara.app_host = FileServer.url
  end

  after { Capybara.reset_sessions! }

  # The focused element's text, if it is the current slide's heading
  FOCUSED_HEADING = <<~'JS'.strip.freeze
    (function () {
      var el = document.activeElement, slide = Reveal.getCurrentSlide();
      if (!el || !slide || el !== slide.querySelector('h1, h2')) return null;
      return el.textContent.replace(/\s+/g, ' ').trim();
    })()
  JS

  CHEVRONS_OPACITY = "getComputedStyle(document.querySelector('.reveal .controls')).opacity".freeze

  def load_presentation
    visit FixtureBuilder::URL_PATH
    wait_for_reveal
  end

  # The focus follows a slide change a frame late where the slide had to be
  # fitted first, and a follower's only once the scroller's position arrived
  def expect_focus_on_heading(text)
    wait_for_js("#{FOCUSED_HEADING} === #{text.to_json}", timeout: Capybara.default_max_wait_time)
    expect(page.evaluate_script(FOCUSED_HEADING)).to eq(text)
  end

  # The chevrons as a screen reader comes by them: the directions in the
  # page's order, and their names
  def chevron_order
    page.evaluate_script(<<~'JS')
      Array.prototype.map.call(document.querySelectorAll('.reveal .controls button'), function (button) {
        return button.className.match(/navigate-(\w+)/)[1];
      })
    JS
  end

  def chevron_names
    page.evaluate_script(<<~JS)
      Array.prototype.map.call(document.querySelectorAll('.reveal .controls button'), function (button) {
        // Its text, not Reveal's aria-label, which would win over it
        return button.hasAttribute('aria-label') ? 'aria-label!' : button.querySelector('.visually-hidden').textContent;
      })
    JS
  end

  def chevron_names_at(h, v)
    page.execute_script("Reveal.slide(#{h}, #{v})")
    chevron_names
  end

  # A screen reader's activation (VoiceOver's and TalkBack's double tap) is a
  # click on the element itself, wherever a finger is: no pointer comes down
  # on it first, and pointer-events: none doesn't stop it
  def activate_chevron(direction)
    page.execute_script("document.querySelector('.reveal .controls .navigate-#{direction}').click()")
  end

  # ---------------------------------------------------------------------------
  # The focus goes to each new slide's heading
  # ---------------------------------------------------------------------------

  describe 'focus' do
    it 'goes to the heading of every slide the deck moves to, never on load, and leaves no Tab stop behind' do
      load_presentation

      # Reveal's role="application" hands every key to the page, and a screen
      # reader then offers none of its own ways to read. Its live region read
      # out a whole slide in one go on every change
      expect(page).to have_css('.reveal:not([role])')
      expect(page).to have_css('.reveal .aria-status[hidden]', visible: :all)

      # On load nothing takes the focus: a screen reader starts at the top of
      # the page, as on any other
      expect(page.evaluate_script('document.activeElement === document.body')).to be true
      expect(page).to have_no_css('[data-slide-start]', visible: :all)

      # → to the table of contents: its heading is there for this alone
      press(:right)
      expect_focus_on_heading('Inhaltsverzeichnis')
      expect(page).to have_css('#TOC h1.visually-hidden[data-slide-start][tabindex="-1"]', visible: :all)

      # Tab goes on into the slide, and the heading is a heading again, no
      # Tab stop on the way back
      press(:tab)
      expect(active_element_id).to eq('toc-filter-sprache')
      expect(page).to have_no_css('[data-slide-start], #TOC h1[tabindex]', visible: :all)

      # A song picked from the list. Reveal hadn't rendered it so far, and its
      # slide is invisible until slide-zoom.js has fitted it (night.css): what
      # is invisible takes no focus, so the focus follows once it is fitted
      expect(page).to have_css('#imagine---john-lennon > .slide-content:not([data-fitted])', visible: :all) # else this proves nothing
      click_link('Imagine - John Lennon')
      expect_focus_on_heading('Imagine')

      # ↓ down the song: the keys still reach Reveal from a heading, the focus
      # moves on, and the title it left is as it was
      press(:down)
      expect_focus_on_heading('Intro')
      expect(page).to have_css('[data-slide-start]', count: 1, visible: :all)
      expect(page).to have_css('#imagine---john-lennon h1:not([tabindex])', visible: :all)

      # 📖 takes the focus along from a corner button too
      find('#go-to-toc').click
      expect_focus_on_heading('Inhaltsverzeichnis')

      # Pressed on the table of contents itself it changes no slide, and still
      # brings the focus back to the top of the list
      press(:tab)
      expect(active_element_id).to eq('toc-filter-sprache') # else this proves nothing
      find('#go-to-toc').click
      expect_focus_on_heading('Inhaltsverzeichnis')

      # Coming back to the tab leaves the focus where it was. Reveal would
      # move it to <body> (focusBodyOnPageVisibilityChange), and a screen
      # reader with it to the top of the page, each time a phone is unlocked
      page.execute_script("document.dispatchEvent(new Event('visibilitychange'))")
      expect(page.evaluate_script('document.hidden')).to be false # else Reveal wouldn't have moved it anyway
      expect(page.evaluate_script(FOCUSED_HEADING)).to eq('Inhaltsverzeichnis')
    end

    it 'stays in the Vollbild runway while the deck moves behind it' do
      visit "#{FixtureBuilder::URL_PATH}?runway"
      wait_for_reveal
      # From ⚙️'s menu, which closes as the runway opens: the focus it would
      # give back to ⚙️ stays in the runway
      click_button('Einstellungen')
      within('#settings-modal') { click_button('Vollbild') }
      expect(page).to have_visible('#fullscreen-runway')
      expect(page).to have_no_css('#settings-modal[open]')
      expect(active_element_id).to eq('runway-title')

      # As a follower's deck is moved by whoever scrolls. The dialogs are
      # modal, so the deck behind them is inert and takes no focus anyway;
      # the runway is a <div>, and the Einleitung behind it would
      page.execute_script('Reveal.slide(2, 0)')
      expect(slide_indices).to eq([2, 0])
      expect(page).to have_css('#einleitung > .slide-content[data-fitted]', visible: :all) # else it took no focus anyway
      expect(active_element_id).to eq('runway-title')
      expect(page).to have_no_css('[data-slide-start]', visible: :all)
    end

    it 'goes back to the button that opened a dialog as it closes, through every dialog that opened another, or to the slide\'s heading' do
      load_presentation
      # Safari gives a button no focus when it is pressed, VoiceOver's double
      # tap included, and nor does a click from script: Chrome then has
      # nothing to give the focus back to either
      press_button = ->(id) { page.execute_script("document.getElementById('#{id}').click()") }
      expect_focus_on = lambda do |id|
        wait_for_js("document.activeElement && document.activeElement.id === #{id.to_json}")
        expect(active_element_id).to eq(id)
      end

      # A dialog that opens by itself (a guest's invitation, a new build's
      # dialog) has nothing to go back to: the slide's heading
      page.execute_script("document.getElementById('update-modal').showModal()")
      page.execute_script("document.getElementById('update-modal').close()")
      expect(page).to have_no_css('#update-modal[open]')
      wait_for_js("#{FOCUSED_HEADING} !== null")
      expect(page.evaluate_script(FOCUSED_HEADING)).not_to be_nil

      sleep 1 # another errand: a dialog opened just as one closed belongs to its
      press_button.('open-settings')
      expect(page).to have_css('#settings-modal[open]')
      press_button.('settings-close')
      expect_focus_on.('open-settings')

      # ⚙️ › Hintergrund: the menu closes as the background's dialog opens
      page.execute_script('document.activeElement.blur()')
      press_button.('open-settings')
      press_button.('open-background')
      expect(page).to have_css('#background-modal[open]')
      expect(page).to have_no_css('#settings-modal[open]')
      press_button.('background-close')
      expect_focus_on.('open-settings')

      # 🔥 › 🎟️, closed by Esc
      page.execute_script('document.activeElement.blur()')
      press_button.('multiplex-status-button')
      press_button.('session-join')
      expect(page).to have_css('#join-modal[open]')
      press(:escape)
      expect(page).to have_no_css('#join-modal[open]')
      expect_focus_on.('multiplex-status-button')

      # „Lieder von", in the table of contents
      page.execute_script('Reveal.slide(1, 0)')
      expect_focus_on_heading('Inhaltsverzeichnis')
      press_button.('toc-filter-gastgeber-open')
      expect(page).to have_css('#gastgeber-modal[open]')
      press_button.('gastgeber-ok')
      expect_focus_on.('toc-filter-gastgeber-open')

      # Logging in as host: 🔥 › 🔑, the password sent without a click (the
      # keyboard's Go), „Lieder von" by itself, then the QR code as that
      # closes. One errand: back to 🔥
      press_button.('multiplex-status-button')
      press_button.('host-login')
      expect(page).to have_css('#host-modal[open]')
      page.execute_script(<<~JS)
        document.getElementById('host-pw').value = window.MULTIPLEX.password;
        document.querySelector('#host-modal form').requestSubmit();
      JS
      expect(page).to have_css('#gastgeber-modal[open]')
      press_button.('gastgeber-ok')
      expect(page).to have_css('#qr-modal[open]')
      press_button.('qr-close')
      expect(page).to have_no_css('#qr-modal[open]')
      expect_focus_on.('multiplex-status-button')
    end
  end

  # ---------------------------------------------------------------------------
  # Reveal's chevrons: the only way to page with a screen reader on a phone
  # ---------------------------------------------------------------------------

  describe 'chevrons' do
    it 'are named in German by where they lead, in the order they are needed, in a landmark of their own' do
      load_presentation

      # ˅ first: it is what comes after a slide's last line. Reveal's own
      # order is left, right, up, down
      expect(chevron_order).to eq(%w[down up right left])
      expect(page).to have_css('.reveal > .controls[role="none"] > nav[aria-label="Blättern"] > button',
                               count: 4, visible: :all)

      # On the title slide the book only goes right. A chevron with nowhere
      # to go is hidden from everyone (reveal.css: visibility), so it is
      # never offered
      expect(chevron_names).to eq(['Weiter', 'Zurück', 'Nächste Seite: Inhaltsverzeichnis', 'Vorherige Seite'])
      expect(page).to have_css('.reveal .controls button', count: 1)
      expect(page).to have_css('.reveal .controls .navigate-right.enabled')

      # Down and up name the slide they lead to; right and left the song, or
      # the page where it is none (the table of contents, the Einleitung)
      expect(chevron_names_at(2, 0)).to eq(['Weiter: Willkommen', 'Zurück',
                                            'Nächstes Lied: 74-75',
                                            'Vorherige Seite: Inhaltsverzeichnis'])
      expect(chevron_names_at(3, 1)).to eq(['Weiter: Strophe 1', 'Zurück: 74-75',
                                            'Nächstes Lied: Across the universe',
                                            'Vorherige Seite: Einleitung'])
      # A song's title in its own language, for a screen reader's voice (the
      # fixture's 74-75 is tagged Deutsch, the page's own); the words around
      # it, and a sub-slide's heading, in the page's
      langs = page.evaluate_script(<<~JS)
        Array.prototype.map.call(document.querySelectorAll('.reveal .controls button'), function (button) {
          var title = button.querySelector('.visually-hidden [lang]');
          return title ? [title.lang, title.textContent] : 'none'; // a null would be dropped on its way to Ruby
        })
      JS
      expect(langs).to eq(['none', 'none', ['en', 'Across the universe'], 'none'])
      expect(chevron_names_at(4, 0)).to eq(['Weiter: Intro', 'Zurück',
                                            'Nächstes Lied: I Have a Dream',
                                            'Vorheriges Lied: 74-75'])
      # A song's artist stands beside its title, not in it
      expect(chevron_names_at(6, 0)[2]).to eq('Nächstes Lied: Riptide')
      # The book's last slide
      expect(chevron_names_at(7, 1)).to eq(['Weiter', 'Zurück: Riptide', 'Nächste Seite',
                                            'Vorheriges Lied: Imagine'])
    end

    it 'stay on a touch screen, unseen: activated they page once, the keyboard\'s focus shows them, and below 500px they keep to the edges' do
      # Touch emulation is what makes Chrome report a coarse primary pointer
      page.driver.browser.page.command('Emulation.setTouchEmulationEnabled', enabled: true, maxTouchPoints: 5)
      load_presentation
      expect(page.evaluate_script("matchMedia('(pointer: coarse)').matches")).to be true # else this proves nothing
      # Invisible and out of a finger's way: mobile_spec.rb

      activate_chevron('right')
      expect(slide_indices).to eq([1, 0])
      expect_focus_on_heading('Inhaltsverzeichnis')

      # A keyboard reaches them as well (a Bluetooth one, a braille display's
      # keys): after the slide's last control comes ˅. The Einleitung's title
      # slide has no control at all
      page.execute_script('Reveal.slide(2, 0)')
      expect_focus_on_heading('Einleitung')
      press(:tab)
      expect(page.evaluate_script("document.activeElement.classList.contains('navigate-down')")).to be true
      # With the focus on one of them they show, or it would sit on nothing
      wait_for_js("#{CHEVRONS_OPACITY} === '1'")
      expect(page.evaluate_script(CHEVRONS_OPACITY)).to eq('1')
      press(:enter)
      expect(slide_indices).to eq([2, 1])
      expect_focus_on_heading('Willkommen')

      # Below 500px reveal.css gathers them in the bottom right corner, on top
      # of ⚙️: a finger feeling its way across the screen would find the one
      # where it looks for the other. night.css keeps them at the edges
      page.driver.browser.resize(width: 375, height: 667)
      load_presentation
      expect(page.evaluate_script('innerWidth')).to be < 500 # else this proves nothing
      left, up, right, down = page.evaluate_script(<<~JS)
        ['left', 'up', 'right', 'down'].map(function (direction) {
          var r = document.querySelector('.reveal .controls .navigate-' + direction).getBoundingClientRect();
          return [(r.left + r.width / 2) / innerWidth, (r.top + r.height / 2) / innerHeight];
        })
      JS
      expect(left[0]).to be < 0.25
      expect(left[1]).to be_within(0.1).of(0.5)
      expect(right[0]).to be > 0.75
      expect(right[1]).to be_within(0.1).of(0.5)
      expect(up[0]).to be_within(0.1).of(0.5)
      expect(up[1]).to be < 0.25
      expect(down[0]).to be_within(0.1).of(0.5)
      expect(down[1]).to be > 0.75
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end
  end

  # ---------------------------------------------------------------------------
  # Live scrolling
  # ---------------------------------------------------------------------------

  describe 'live scrolling' do
    it 'leaves whoever scrolls the chevrons up and down the song, unseen, and takes a follower\'s focus along with its deck' do
      secret = nil
      using_session(:host) do
        load_presentation
        log_in_as_host
        secret = session_secret
      end
      using_session(:guest) do
        join_session(secret)
        expect(page).to have_css('#multiplex-status', text: 'Kein Live-Scrollen aktiv') # connected
      end

      using_session(:host) do
        page.execute_script('Reveal.slide(3, 0)') # 74-75
        start_live(mode: :self)
        expect(page).to have_css('body.live-scroller')

        # Nobody sees them (a sighted scroller has the arrow keys and the
        # swipes), but they are in the page: with a screen reader on, they
        # are the only way down the song. ‹ and › are gone, like the keys
        # that would leave it
        expect(page).to have_css('.reveal .controls', visible: :hidden)
        expect(page.evaluate_script(CHEVRONS_OPACITY)).to eq('0')
        shown = page.evaluate_script(<<~JS)
          ['down', 'up', 'right', 'left'].map(function (direction) {
            return getComputedStyle(document.querySelector('.reveal .controls .navigate-' + direction)).display !== 'none';
          })
        JS
        expect(shown).to eq([true, true, false, false])
        expect(chevron_names.first).to eq('Weiter: Intro')
      end

      # The follower's deck is taken to the song, and its focus with it: to a
      # slide Reveal hadn't rendered from the book's title, so once it is
      # fitted. A follower itself has no chevrons, it cannot page
      using_session(:guest) do
        expect(page).to have_css('#multiplex-status', text: 'Folgt')
        expect_focus_on_heading('74-75')
        expect(page).to have_no_css('.reveal .controls')
      end

      using_session(:host) do
        activate_chevron('down')
        expect(slide_indices).to eq([3, 1])
        expect_focus_on_heading('Intro')
      end
      using_session(:guest) do
        expect_focus_on_heading('Intro')
        expect(slide_indices).to eq([3, 1])
      end

      # The end takes everyone to the table of contents, and the focus to its
      # heading: the host's too, from 🔥, where the closing dialog left it
      using_session(:host) do
        press_live('Live-Scrollen beenden')
        expect(page).to have_no_css('body.live-scroller')
        expect(slide_indices).to eq([1, 0])
        expect_focus_on_heading('Inhaltsverzeichnis')
      end
      using_session(:guest) do
        expect_focus_on_heading('Inhaltsverzeichnis')
        expect(page).to have_css('#multiplex-toast.visible', text: 'Du kannst jetzt wieder frei navigieren')
        # Seen and heard alike: the toast is the live region. Filled while
        # visibility: hidden and shown after, VoiceOver read it out twice; it
        # is hidden by its opacity alone now, and empty meanwhile
        expect(page).to have_css('#multiplex-toast.visible[role="status"]:not([aria-hidden])')
        expect(page).to have_no_css('[role="status"].visually-hidden, .visually-hidden [role="status"], [aria-live].visually-hidden', visible: :all)
        expect(page).to have_no_css('#multiplex-toast.visible', wait: 8)
        expect(page).to have_css('#multiplex-toast:empty', visible: :all)
        expect(page.evaluate_script("getComputedStyle(document.getElementById('multiplex-toast')).visibility")).to eq('visible')
      end
    end
  end
end
