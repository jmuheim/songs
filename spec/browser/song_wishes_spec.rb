require 'capybara/rspec'

# The ⭐ and ❤️ on each song (wish_button in lib/build_helpers.rb, wired by
# style/wishes.js, carried over multiplex by style/body-controls.html). One
# button in the song's TOC row and one on its title slide, under the same
# slug. Outside a session, every device's stars are its playlist, kept on it
# and numbered. In a session the host's playlist is the room's, and the
# guests' hearts are wishes, counted across the room; a guest's own playlist
# waits for afterwards. Once the playlist is started, „Nächstes Lied" on a
# song's last slide goes along it, and on to what its dialog says comes
# after it. See
# decisions/2026-11-11-guests-wish-for-songs-with-a-heart-counted-per-session.md,
# decisions/2026-11-26-the-hosts-playlist-and-the-next-song-button.md,
# decisions/2026-12-01-every-device-has-a-playlist-of-its-own.md and
# decisions/2026-12-05-a-playlist-runs-once-it-is-started.md.
RSpec.describe 'Song wishes (❤️)', :js, type: :feature do
  before(:all) do
    FixtureBuilder.build!
    FileServer.start
    MultiplexServer.start
    Capybara.app_host = FileServer.url
  end

  after { Capybara.reset_sessions! }

  IMAGINE  = 'imagine---john-lennon'.freeze
  CONNELLS = 'the-connells'.freeze
  RIPTIDE  = 'riptide---vance-joy'.freeze
  DREAM    = 'i-have-a-dream---abba'.freeze

  def toc_heart(slug)   = %(#TOC ol li button.song-wish[data-song="#{slug}"])
  def title_heart(slug) = %(section##{slug} button.song-wish[data-song="#{slug}"])

  # A heart in the given state: pressed (this device wishes the song) or not,
  # with `count` devices wishing it (nil: the count is empty, i.e. none; a
  # playlist's place reads "1.", "2.", …)
  def expect_heart(selector, pressed:, count:, visible: true)
    expect(page).to have_css("#{selector}[aria-pressed=\"#{pressed}\"]", visible: visible)
    # Another shape, not only another shade: an outline, filled once pressed
    fill, color = page.evaluate_script(<<~JS)
      (function (style) { return [style.fill, style.color]; })(getComputedStyle(document.querySelector(#{"#{selector} .song-wish-heart .icon".to_json})))
    JS
    expect(fill).to eq(pressed ? color : 'none')
    if count
      expect(page).to have_css("#{selector} .song-wish-count", text: count.to_s, exact_text: true, visible: visible)
    else
      expect(page).to have_css("#{selector} .song-wish-count:empty", visible: :all)
    end
  end

  def go_to_toc
    click_link 'Inhaltsverzeichnis' # the 📖 control
    expect(page).to have_css('#TOC.present')
  end

  def end_session
    open_live_scroll_dialog
    within('#multiplex-info-modal') { click_button('Singrunde beenden') }
    expect(page).to have_css('#multiplex-status', text: 'Singrunde starten')
  end

  # ⚙️ › „Playlist", every device's
  def open_playlist_dialog
    click_button('Einstellungen')
    within('#settings-modal') { click_button('Playlist') }
    expect(page).to have_visible('#playlist-modal')
  end

  # 🔥 › „Gäste dürfen Lieder wünschen", the host's
  def let_guests_wish(on)
    open_live_scroll_dialog
    within('#multiplex-info-modal') do
      on ? check('Gäste dürfen Lieder wünschen') : uncheck('Gäste dürfen Lieder wünschen')
      click_button('Schliessen')
    end
  end

  # The mark's icon (style/icons/icons.svg): 'heart' or 'star'
  def expect_symbol(selector, icon)
    expect(page).to have_css("#{selector} .song-wish-heart use[href='#icon-#{icon}']", visible: :all)
  end

  def slide_indices
    page.evaluate_script("[Reveal.getIndices().h, Reveal.getIndices().v]")
  end

  # A song's last sub-slide, where its „Nächstes Lied" is
  def last_slide_of(h)
    page.evaluate_script("Reveal.getHorizontalSlides()[#{h}].querySelectorAll(':scope > section').length - 1")
  end

  NEXT_BUTTON = 'section.present .playlist-next'.freeze
  TOC_BUTTON = 'section.present .playlist-toc'.freeze
  DONE = 'section.present .playlist-done'.freeze

  # ⚙️ › „Playlist" › „Am Ende der Playlist"
  def after_the_list(choice)
    open_playlist_dialog
    select choice, from: 'Am Ende der Playlist'
    within('#playlist-modal') { click_button('Schliessen') }
  end

  # A song's last sub-slide, shown, where its way on is
  def to_the_end_of(h)
    last = last_slide_of(h)
    page.execute_script("Reveal.slide(#{h}, #{last})")
    wait_for_js("Reveal.getIndices().h === #{h} && Reveal.getIndices().v === #{last}")
    expect(slide_indices).to eq([h, last])
  end

  # The playlist dialog's list, row by row: each song's place and its title
  def expect_playlist(*names)
    expect(page).to have_css('#playlist-list li', count: names.size)
    names.each.with_index(1) do |name, place|
      expect(page).to have_css("#playlist-list li:nth-child(#{place}) .playlist-place", text: "#{place}.", exact_text: true)
      expect(page).to have_css("#playlist-list li:nth-child(#{place}) .playlist-song", text: name, exact_text: true)
    end
  end

  # A finger's drag from the middle of `from` to the point `to`, through CDP's
  # touches (the browser's own, which scroll and are captured). `hold`: it
  # holds still first, long enough for a row to take it as a drag (HOLD_MS,
  # body-controls.html): a sleep, as it is the gesture's own length, no
  # state to wait for
  def finger_drag(from, to, hold: false)
    (x, y), (_, to_y) = point_of(from), to
    cdp = page.driver.browser.page
    cdp.command('Input.dispatchTouchEvent', type: 'touchStart', touchPoints: [{ x: x, y: y }])
    sleep 0.5 if hold
    (1..10).each { |i| cdp.command('Input.dispatchTouchEvent', type: 'touchMove', touchPoints: [{ x: x, y: y + (to_y - y) * i / 10.0 }]) }
    cdp.command('Input.dispatchTouchEvent', type: 'touchEnd', touchPoints: [])
  end

  # The middle of the first element `selector` finds, or its top (`top: 2`
  # pixels below it) or its bottom (`bottom: 2` pixels above it), in the
  # window's coordinates
  def point_of(selector, top: nil, bottom: nil)
    y = if top then "r.top + #{top}" elsif bottom then "r.bottom - #{bottom}" else 'r.top + r.height / 2' end
    page.evaluate_script(<<~JS)
      (function (r) { return [r.left + r.width / 2, #{y}]; })(
        document.querySelector(#{selector.to_json}).getBoundingClientRect())
    JS
  end

  it 'stars a song on any device outside a session, and in one wishes for it as a heart: from the TOC row or the title slide alike, outlasting a reload, gone with the session' do
    visit FixtureBuilder::URL_PATH
    wait_for_reveal
    go_to_toc
    # Outside a session, password or none: a ⭐, for this device's playlist,
    # with nothing on it yet
    expect_heart(toc_heart(IMAGINE), pressed: false, count: nil)
    expect_symbol(toc_heart(IMAGINE), 'star')
    expect(page).to have_css("#{toc_heart(IMAGINE)} .visually-hidden", text: 'Auf die Playlist: Imagine', exact_text: true, visible: :all)

    log_in_as_host
    expect_heart(toc_heart(IMAGINE), pressed: false, count: nil)
    expect_symbol(toc_heart(IMAGINE), 'heart')
    expect(page).to have_css("#{toc_heart(IMAGINE)} .visually-hidden", text: 'Lied wünschen: Imagine, 0 Wünsche', visible: :all)

    find(toc_heart(IMAGINE)).click
    expect_heart(toc_heart(IMAGINE), pressed: true, count: 1)
    expect(page).to have_css("#{toc_heart(IMAGINE)} .visually-hidden", text: 'Lied wünschen: Imagine, 1 Wunsch', visible: :all)
    # What the press did, for the eye and for a screen reader, which doesn't
    # read out a label as it changes
    expect(page).to have_css('#multiplex-toast.visible', text: 'Imagine gewünscht, 1 Wunsch')
    # The song's title in its own language, for a screen reader's voice, in
    # the label and the toast alike (inject_song_languages)
    expect(page).to have_css("#{toc_heart(IMAGINE)} .visually-hidden span[lang='en']", text: 'Imagine', exact_text: true, visible: :all)
    expect(page).to have_css("#multiplex-toast span[lang='en']", text: 'Imagine', exact_text: true)
    expect(page).to have_css('#TOC.present') # a wish does not navigate
    expect_heart(toc_heart(CONNELLS), pressed: false, count: nil) # only that song

    # In the TOC the hearts stand in one column at the row's right edge, with
    # a count beside them (Imagine) or without, and the title runs on under
    # the heart, fading out into the list's own background instead of ending
    # in "…" (as under the stars outside a session, toc_filter_spec.rb).
    heart_rights, list_right, overflow, fade, fade_origin, list_background = page.evaluate_script(<<~JS)
      [Array.from(document.querySelectorAll('#TOC ol li .song-wish-heart')).map(function (heart) {
         return Math.round(heart.getBoundingClientRect().right);
       }),
       Math.round(document.querySelector('#TOC ol').getBoundingClientRect().right),
       getComputedStyle(document.querySelector('#TOC ol li a')).textOverflow,
       getComputedStyle(document.querySelector('#TOC ol li button.song-wish')).backgroundImage,
       getComputedStyle(document.querySelector('#TOC ol li button.song-wish')).backgroundOrigin,
       getComputedStyle(document.body).backgroundColor]
    JS
    expect(heart_rights.uniq.size).to eq(1)
    # …ending at the list's edge, as the titles start at it, no wider a gap
    expect(heart_rights.first).to be_within(1).of(list_right)
    expect(overflow).to eq('clip')
    expect(fade).to start_with('linear-gradient').and include(list_background)
    # From the border's outer edge: from the padding's, the gradient repeated
    # its transparent start under the 2px border, and a long title peeked out
    # beside the heart (on a phone)
    expect(fade_origin).to eq('border-box')
    # Focused by the keyboard, a star's ring lies over the next row's star,
    # whose button reaches over the ring's lower edge
    press(:tab)           # on to the next row
    press([:shift, :tab]) # and back, by the keyboard: with its ring
    expect(page).to have_css("#{toc_heart(IMAGINE)}:focus-visible")
    focused_z, next_z = page.evaluate_script(<<~JS)
      [getComputedStyle(document.activeElement).zIndex,
       getComputedStyle(document.activeElement.closest('li').nextElementSibling.querySelector('button.song-wish')).zIndex]
    JS
    expect(focused_z).to eq('1')
    expect(next_z).to eq('auto')

    # The song's title slide carries the same wish
    click_link 'Imagine - John Lennon'
    expect(page).to have_css("section##{IMAGINE}.present")
    expect_heart(title_heart(IMAGINE), pressed: true, count: 1)

    # A reload keeps it: the wishes live with the session. Reveal writes the
    # address within a second; the reload must come back to this slide.
    wait_for_js("location.hash === '#/#{IMAGINE}'")
    page.refresh
    wait_for_reveal
    expect(page).to have_css("section##{IMAGINE}.present")
    expect_heart(title_heart(IMAGINE), pressed: true, count: 1)

    # Taken back from the title slide, it is gone in the TOC too
    find(title_heart(IMAGINE)).click
    expect_heart(title_heart(IMAGINE), pressed: false, count: nil)
    expect_heart(toc_heart(IMAGINE), pressed: false, count: nil, visible: :all) # the TOC is not the present slide
    expect(page).to have_css('#multiplex-toast.visible', text: 'Wunsch für Imagine zurückgenommen, 0 Wünsche')

    # Wished again, then the session ends. The host's hearts are its
    # playlist, kept on the device rather than with the session: they stay,
    # numbered now, with nobody to count
    find(title_heart(IMAGINE)).click
    expect_heart(title_heart(IMAGINE), pressed: true, count: 1)
    end_session
    expect(page.evaluate_script("localStorage.getItem('multiplex-session')")).to be_nil
    expect_heart(title_heart(IMAGINE), pressed: true, count: '1.')
    expect_symbol(title_heart(IMAGINE), 'star')
    expect(page).to have_css("#{title_heart(IMAGINE)} .visually-hidden", text: 'Auf die Playlist: Imagine, Platz 1', visible: :all)

    # …and the next evening starts with them
    log_in_as_host
    expect_heart(title_heart(IMAGINE), pressed: true, count: 1)
  end

  it 'lists the playlist in ⚙️ › „Playlist“: ↑ ↓ (shown to the keyboard) and a row dragged put it in order, ✕ takes a song off, „Zufällig ordnen“ shuffles it, „Kopieren“ copies it as text, a title is no link; „Playlist starten“ runs it, and the select says what comes after it' do
    visit FixtureBuilder::URL_PATH
    wait_for_reveal
    go_to_toc
    find(toc_heart(IMAGINE)).click
    find(toc_heart(CONNELLS)).click
    find(toc_heart(RIPTIDE)).click

    open_playlist_dialog
    expect_playlist('Imagine - John Lennon', '74-75 - The Connells', 'Riptide - Vance Joy')
    expect(page).to have_css("#playlist-list li .playlist-grip use[href='#icon-star']", count: 3, visible: :all) # the handles
    expect(page).to have_button('Imagine - John Lennon nach oben', disabled: true, visible: :all) # first already
    expect(page).to have_button('Riptide - Vance Joy nach unten', disabled: true, visible: :all) # last already
    # Its titles in their own language; the fixture's 74-75 is tagged
    # Deutsch, the page's own
    expect(page).to have_css("#playlist-list li[data-song='#{RIPTIDE}'] .playlist-song span[lang='en']", text: 'Riptide - Vance Joy', exact_text: true)
    expect(page).to have_css("#playlist-list li[data-song='#{RIPTIDE}'] .playlist-up span[lang='en']", text: 'Riptide - Vance Joy', exact_text: true, visible: :all)
    expect(page).to have_no_css("#playlist-list li[data-song='#{CONNELLS}'] [lang]", visible: :all)

    # „Kopieren": the list as text, a song to a line, its name as the table
    # of contents gives it, to share it or to print it (./word). The
    # clipboard is the browser's; what is written to it is caught here.
    page.execute_script(<<~JS)
      navigator.clipboard.writeText = function (text) { window.copied = text; return Promise.resolve(); };
    JS
    click_button('Kopieren')
    expect(page).to have_css('#playlist-status', text: '3 Lieder in die Zwischenablage kopiert', visible: :all)
    expect(page.evaluate_script('window.copied')).to eq("1. Imagine - John Lennon\n2. 74-75 - The Connells\n3. Riptide - Vance Joy")
    page.execute_script("navigator.clipboard.writeText = function () { return Promise.reject(new Error('denied')); }")
    click_button('Kopieren')
    expect(page).to have_css('#playlist-status', text: 'Kopieren hat nicht geklappt', visible: :all)

    # ↑ ↓ are the keyboard's and a screen reader's (a pointer drags the
    # row): out of sight, though in the page, until the keyboard's focus is
    # in their row, which then stands out from edge to edge. ✕ always shows.
    shown = lambda do
      page.evaluate_script(<<~JS)
        Array.prototype.map.call(document.querySelectorAll('#playlist-list li'), function (li) {
          return ['.playlist-up', '.playlist-down', '.playlist-remove'].map(function (button) {
            return li.querySelector(button).getBoundingClientRect().width > 1;
          });
        })
      JS
    end
    shade = ->(row) { page.evaluate_script("getComputedStyle(document.querySelector('#playlist-list li:nth-child(#{row})')).backgroundColor") }
    list_background = page.evaluate_script("getComputedStyle(document.getElementById('playlist-list')).backgroundColor")
    expect(shown.call).to eq([[false, false, true]] * 3)
    expect(shade.call(3)).to eq(list_background)
    # Into Riptide's row from the ✕ before it (focused from script: a click
    # takes its song off), on to its ↑ by the keyboard
    page.execute_script("document.querySelector('#playlist-list li:nth-child(2) .playlist-remove').focus()")
    press(:tab)
    expect(page).to have_css('#playlist-list li:nth-child(3) .playlist-up:focus-visible')
    expect(shown.call).to eq([[false, false, true], [false, false, true], [true, true, true]])
    focused = shade.call(3)
    expect(focused).not_to eq(list_background)

    # ↑ moves a song up a place, the focus staying with it for the next press,
    # and a screen reader hears where it is now. Its star counts anew.
    press(:enter)
    expect_playlist('Imagine - John Lennon', 'Riptide - Vance Joy', '74-75 - The Connells')
    expect(page.evaluate_script("document.activeElement.closest('li').dataset.song")).to eq(RIPTIDE)
    expect(page.evaluate_script("document.activeElement.className")).to eq('playlist-up')
    expect(shown.call[1]).to eq([true, true, true]) # still the keyboard's focus
    expect(page).to have_css('#playlist-status', text: 'Riptide - Vance Joy: Platz 2', visible: :all)
    expect(page).to have_css("#playlist-status span[lang='en']", text: 'Riptide - Vance Joy', exact_text: true, visible: :all)
    expect_heart(toc_heart(RIPTIDE), pressed: true, count: '2.', visible: :all)
    # Back over Imagine's ✕ to its ↓
    2.times { press([:shift, :tab]) }
    expect(page).to have_css("#playlist-list li[data-song='#{IMAGINE}'] .playlist-down:focus-visible")
    press(:enter)
    expect_playlist('Riptide - Vance Joy', 'Imagine - John Lennon', '74-75 - The Connells')
    expect(page.evaluate_script("document.activeElement.className")).to eq('playlist-down') # likewise
    # A row under the mouse stands out alike: whose ✕ that is
    expect(shade.call(3)).to eq(list_background)
    find('#playlist-list li:nth-child(3)').hover
    expect(shade.call(3)).to eq(focused)

    # Dragged by its row with a real mouse (CDP's own input, not made-up
    # events: the row holds the pointer captured), its title included, a
    # song goes where it is let go: the Connells to the top
    from = point_of('#playlist-list li:nth-child(3) .playlist-song')
    to = point_of('#playlist-list li:nth-child(1)', top: 2)
    mouse = page.driver.browser.mouse
    mouse.move(x: from[0], y: from[1])
    mouse.down
    mouse.move(x: to[0], y: to[1], steps: 8)
    mouse.up
    expect_playlist('74-75 - The Connells', 'Riptide - Vance Joy', 'Imagine - John Lennon')
    expect_heart(toc_heart(CONNELLS), pressed: true, count: '1.', visible: :all)
    expect(page).to have_visible('#playlist-modal') # a drag is no click on the backdrop

    # Let go of above the list, to put a song first: the row moved in the
    # document lost the pointer it held captured, the drag was never told,
    # and hung until the dialog closed
    from = point_of('#playlist-list li:nth-child(3) .playlist-grip')
    to = point_of('#playlist-title')
    mouse.move(x: from[0], y: from[1])
    mouse.down
    mouse.move(x: to[0], y: to[1], steps: 8)
    mouse.up
    expect_playlist('Imagine - John Lennon', '74-75 - The Connells', 'Riptide - Vance Joy')
    expect(page).to have_no_css('.playlist-dragging')

    # Held below a list that scrolls, it scrolls to the list's end and no
    # further: a row moved past the end widened what there was to scroll,
    # and the list scrolled on after it for good. Made low, so it scrolls.
    # The frames are counted in the page: there is no state to wait for
    page.execute_script("document.getElementById('playlist-list').style.cssText = 'flex: none; height: 3em'")
    content = page.evaluate_script("document.getElementById('playlist-list').scrollHeight")
    expect(content).to be > page.evaluate_script("document.getElementById('playlist-list').clientHeight") # else this proves nothing
    from = point_of('#playlist-list li:nth-child(1) .playlist-grip')
    to = point_of('#playlist-start')
    mouse.move(x: from[0], y: from[1])
    mouse.down
    mouse.move(x: to[0], y: to[1], steps: 8)
    scrolled = page.evaluate_async_script(<<~JS)
      var done = arguments[0], list = document.getElementById('playlist-list'), frames = 60;
      (function wait() { if (--frames) requestAnimationFrame(wait); else done([list.scrollHeight, list.scrollTop + list.clientHeight]); })();
    JS
    expect(scrolled).to eq([content, content])
    mouse.up
    expect_playlist('74-75 - The Connells', 'Riptide - Vance Joy', 'Imagine - John Lennon')
    page.execute_script("document.getElementById('playlist-list').style.cssText = ''")

    # A finger scrolls the list as well: on a row, it drags only once it has
    # held still a moment, and on its ⭐ at once
    finger_drag('#playlist-list li:nth-child(1) .playlist-song', point_of('#playlist-list li:nth-child(3)', bottom: 2))
    expect_playlist('74-75 - The Connells', 'Riptide - Vance Joy', 'Imagine - John Lennon')
    finger_drag('#playlist-list li:nth-child(3) .playlist-song', point_of('#playlist-list li:nth-child(1)', top: 2), hold: true)
    expect_playlist('Imagine - John Lennon', '74-75 - The Connells', 'Riptide - Vance Joy')
    finger_drag('#playlist-list li:nth-child(1) .playlist-grip', point_of('#playlist-list li:nth-child(3)', bottom: 2))
    expect_playlist('74-75 - The Connells', 'Riptide - Vance Joy', 'Imagine - John Lennon')

    # ✕ takes a song off, its star with it
    click_button('Imagine - John Lennon entfernen')
    expect_playlist('74-75 - The Connells', 'Riptide - Vance Joy')
    expect_heart(toc_heart(IMAGINE), pressed: false, count: nil, visible: :all)

    # „Zufällig ordnen": never the same order again, so two songs swap
    click_button('Zufällig ordnen')
    expect_playlist('Riptide - Vance Joy', '74-75 - The Connells')
    expect(page).to have_css('#playlist-status', text: 'Zufällig geordnet', visible: :all)
    expect_heart(toc_heart(RIPTIDE), pressed: true, count: '1.', visible: :all)

    # A title is no link: the playlist plays by „Playlist starten"
    within('#playlist-list') { expect(page).to have_no_button('74-75 - The Connells', exact: true) }
    within('#playlist-modal') { click_button('Schliessen') }
    # A song played „einfach so", not started: its end offers no way on
    to_the_end_of(3)
    expect(page).to have_css('section.present .next-line-end', visible: :all)
    expect(page).to have_no_css(NEXT_BUTTON)
    expect(page).to have_no_css(DONE)

    # Started, with the table of contents after it: from its first song,
    # and on by „Nächstes Lied"
    after_the_list('Zum Inhaltsverzeichnis')
    open_playlist_dialog
    click_button('Playlist starten')
    expect(page).not_to have_visible('#playlist-modal')
    wait_for_js('Reveal.getIndices().h === 7')
    expect(slide_indices).to eq([7, 0])
    to_the_end_of(7)
    expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «74-75»')
    expect(page).to have_no_css("#{NEXT_BUTTON} .playlist-next-title[lang]") # Deutsch, the page's
    expect(page).to have_no_css(DONE)
    find(NEXT_BUTTON).click
    wait_for_js('Reveal.getIndices().h === 3')
    expect(slide_indices).to eq([3, 0])
    # The last one: „Playlist fertig", and on to the table of contents
    to_the_end_of(3)
    expect(page).to have_css(DONE, text: 'Playlist fertig')
    expect(page).to have_no_css(NEXT_BUTTON)
    find(TOC_BUTTON, text: 'Zum Inhaltsverzeichnis').click
    expect(page).to have_css('#TOC.present')

    # „Playlist wiederholen": from the top again, where the songs left by
    # „Nächstes Lied" come round anew
    after_the_list('Playlist wiederholen')
    to_the_end_of(3)
    expect(page).to have_css(DONE, text: 'Playlist fertig')
    expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «Riptide»')
    expect(page).to have_no_css(TOC_BUTTON)
    find(NEXT_BUTTON).click
    wait_for_js('Reveal.getIndices().h === 7')
    to_the_end_of(7)
    expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «74-75»')
    expect(page).to have_no_css(DONE)
    find(NEXT_BUTTON).click
    wait_for_js('Reveal.getIndices().h === 3')

    # „Zufällige Lieder": once through, one the table of contents shows that
    # is neither the song itself nor left in this run, the same one for as
    # long as it may still come
    after_the_list('Zufällige Lieder')
    to_the_end_of(3)
    expect(page).to have_css(DONE, text: 'Playlist fertig')
    pick = find("#{NEXT_BUTTON} .playlist-next-title").text
    expect(['Across the universe', 'I Have a Dream', 'Imagine']).to include(pick)
    page.execute_script("Reveal.slide(3, 0)")
    to_the_end_of(3)
    expect(page).to have_css(NEXT_BUTTON, text: "Nächstes Lied: «#{pick}»")

    # „Aufhören": „Playlist fertig", and nothing more
    after_the_list('Aufhören')
    expect(page).to have_css(DONE, text: 'Playlist fertig')
    expect(page).to have_no_css(NEXT_BUTTON)
    expect(page).to have_no_css(TOC_BUTTON)

    # The run is the device's, and kept: a reload still has it, and only
    # „Playlist beenden" ends it
    page.refresh
    wait_for_reveal
    open_playlist_dialog
    expect(page).to have_select('Am Ende der Playlist', selected: 'Aufhören')
    click_button('Playlist beenden')
    expect(page).to have_css('#playlist-status', text: 'Playlist beendet', visible: :all)
    expect(page).to have_button('Playlist starten')
    within('#playlist-modal') { click_button('Schliessen') }
    to_the_end_of(7)
    expect(page).to have_css('section.present .next-line-end', visible: :all)
    expect(page).to have_no_css(DONE)
    expect(page).to have_no_css(NEXT_BUTTON)
  end

  it 'counts the room: every device sees how many wish a song as wishes come and go, a reload included, and a device that fell silent drops out; a guest’s own playlist waits for afterwards' do
    secret = nil
    using_session(:host) do
      visit FixtureBuilder::URL_PATH
      wait_for_reveal
      go_to_toc
      log_in_as_host
      secret = session_secret
      find(toc_heart(IMAGINE)).click
      expect_heart(toc_heart(IMAGINE), pressed: true, count: 1)
    end

    using_session(:guest) do
      # A playlist of its own, made before the evening
      visit FixtureBuilder::URL_PATH
      wait_for_reveal
      go_to_toc
      find(toc_heart(DREAM)).click
      expect_heart(toc_heart(DREAM), pressed: true, count: '1.')

      join_session(secret)
      # Shortened like the host's (log_in_as_host): a device unheard for three
      # rounds is let go, and the host says its wishes again every round
      page.execute_script('window.MULTIPLEX.wishSync = 300')
      go_to_toc
      # The host's wish is counted here within a round, but is not this device's
      expect_heart(toc_heart(IMAGINE), pressed: false, count: 1)
      expect_symbol(toc_heart(IMAGINE), 'heart')
      # Its own playlist is no wish: set aside for the evening, not counted
      expect_heart(toc_heart(DREAM), pressed: false, count: nil)
      # Nor the guest's to say whether the guests may wish
      open_live_scroll_dialog
      expect(page).to have_no_field('Gäste dürfen Lieder wünschen')
      within('#multiplex-info-modal') { click_button('Schliessen') }

      find(toc_heart(IMAGINE)).click
      expect_heart(toc_heart(IMAGINE), pressed: true, count: 2)
      find(toc_heart(CONNELLS)).click
      expect_heart(toc_heart(CONNELLS), pressed: true, count: 1)
    end

    using_session(:host) do
      expect_heart(toc_heart(IMAGINE), pressed: true, count: 2)
      expect_heart(toc_heart(CONNELLS), pressed: false, count: 1)
    end

    using_session(:guest) do
      find(toc_heart(IMAGINE)).click # taken back
      expect_heart(toc_heart(IMAGINE), pressed: false, count: 1)
      # A reload: this device's wishes come back, and are said again
      page.refresh
      wait_for_reveal
      go_to_toc
      expect_heart(toc_heart(CONNELLS), pressed: true, count: 1)
      expect_heart(toc_heart(IMAGINE), pressed: false, count: 1)
    end

    using_session(:host) do
      expect_heart(toc_heart(IMAGINE), pressed: true, count: 1)
      expect_heart(toc_heart(CONNELLS), pressed: false, count: 1)

      # A device that falls silent: a second socket (forceNew, so the relay
      # sees another client) says a wish once and never again, as a guest
      # whose tab was closed would. It is counted, and let go three rounds
      # later. A real tab can't do this: it says its wishes again every round.
      page.execute_script(<<~JS)
        window._spy = io(window.MULTIPLEX.url, { forceNew: true });
        window._spy.on('connect', function() {
          window._spy.emit('multiplex-statechanged', {
            type: 'wish', wishes: ['#{RIPTIDE}'], from: 'spy',
            secret: window.MULTIPLEX.secret, socketId: window.MULTIPLEX.socketId
          });
        });
      JS
      expect_heart(toc_heart(RIPTIDE), pressed: false, count: 1)
      expect_heart(toc_heart(RIPTIDE), pressed: false, count: nil)

      # The host ends the session: the hearts go everywhere, and the wishes with them
      end_session
    end

    using_session(:guest) do
      # The wishes went with the evening, and its own playlist is back
      expect(page).to have_css('#multiplex-status', text: 'Singrunde starten', visible: :all)
      expect(page.evaluate_script("localStorage.getItem('multiplex-session')")).to be_nil
      expect_heart(toc_heart(CONNELLS), pressed: false, count: nil)
      expect_heart(toc_heart(DREAM), pressed: true, count: '1.')
      expect_symbol(toc_heart(DREAM), 'star')
    end
  end

  it "makes the host's playlist: ahead of the evening, starred and numbered, only to read for the guests while the host alone makes it; started, played after a while at a song's end or on moving on, „Nächstes Lied“ along it, and repeated" do
    secret = nil
    using_session(:host) do
      # Days before, at home: no session, and no password needed, its marks
      # are its playlist: a ⭐ rather than a ❤️ (another shape, not only
      # another colour), numbered in the order they are set
      visit FixtureBuilder::URL_PATH
      wait_for_reveal
      go_to_toc
      find(toc_heart(IMAGINE)).click
      find(toc_heart(CONNELLS)).click
      find(toc_heart(RIPTIDE)).click
      expect_heart(toc_heart(IMAGINE), pressed: true, count: '1.')
      expect_heart(toc_heart(CONNELLS), pressed: true, count: '2.')
      expect_heart(toc_heart(RIPTIDE), pressed: true, count: '3.')
      expect_heart(toc_heart(DREAM), pressed: false, count: nil)
      expect_symbol(toc_heart(CONNELLS), 'star')
      expect(page).to have_css("#{toc_heart(CONNELLS)} .visually-hidden", text: 'Auf die Playlist: 74-75, Platz 2', visible: :all)

      # The evening: the playlist is there. While the guests may wish, its
      # marks are hearts again, one vote each…
      log_in_as_host
      expect_heart(toc_heart(CONNELLS), pressed: true, count: 1)
      expect_symbol(toc_heart(CONNELLS), 'heart')
      # …and once the host alone makes it, stars with their places
      let_guests_wish(false)
      expect_heart(toc_heart(CONNELLS), pressed: true, count: '2.')
      secret = session_secret
    end

    using_session(:guest) do
      join_session(secret)
      page.execute_script('window.MULTIPLEX.wishSync = 300')
      go_to_toc
      # The host's playlist, as the host numbers it, and not the guest's to change
      expect_heart(toc_heart(IMAGINE), pressed: true, count: '1.')
      expect_heart(toc_heart(CONNELLS), pressed: true, count: '2.')
      expect_heart(toc_heart(DREAM), pressed: false, count: nil)
      expect_symbol(toc_heart(IMAGINE), 'star')
      expect(page).to have_css("#{toc_heart(DREAM)}[disabled]")
      # Its own playlist is its own to order and to shuffle, for afterwards,
      # but the host starts the room's
      open_playlist_dialog
      expect(page).to have_button('Zufällig ordnen', disabled: true) # nothing on it
      expect(page).to have_no_button('Playlist starten')
      within('#playlist-modal') { click_button('Schliessen') }
    end

    using_session(:host) do
      # Live scrolling the first song to its last slide, the playlist not
      # started: no way on there, and stayed at, not played
      page.execute_script('Reveal.slide(6, 0)') # Imagine
      wait_for_js('Reveal.getIndices().h === 6')
      start_live(mode: :self)
      expect(page).to have_css('#multiplex-status', text: 'Du scrollst live')
      page.execute_script('window.MULTIPLEX.playedAfter = 300')
      to_the_end_of(6)
      sleep 0.6
      expect(page).to have_no_css(NEXT_BUTTON)
      expect(page).to have_no_css("#{toc_heart(IMAGINE)}.song-played", visible: :all)
      # Started: from the first song on the playlist, the room along. The
      # next one waits at its end. Played only after a while there, here
      # longer than this example takes
      page.execute_script('window.MULTIPLEX.playedAfter = 600000')
      open_playlist_dialog
      click_button('Playlist starten')
      wait_for_js('Reveal.getIndices().v === 0')
      expect(slide_indices).to eq([6, 0])
      to_the_end_of(6)
      expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «74-75»')
    end

    using_session(:guest) do
      wait_for_js('Reveal.getIndices().h === 6 && Reveal.getIndices().v > 0')
      expect(page).to have_no_css("#{toc_heart(IMAGINE)}.song-played", visible: :all) # reached, not yet played
      # A follower has no way on of its own
      expect(page).to have_no_css(NEXT_BUTTON)
    end

    using_session(:host) do
      # „Nächstes Lied" takes the room on, live scrolling going on with it…
      find(NEXT_BUTTON).click
      wait_for_js('Reveal.getIndices().h === 3')
      expect(slide_indices).to eq([3, 0])
      expect(page).to have_css('#multiplex-status', text: 'Du scrollst live')
    end
    using_session(:guest) do
      wait_for_js('Reveal.getIndices().h === 3')
      expect(slide_indices).to eq([3, 0])
      # …and the song it left is played: a ✓, and the rest move up one
      expect(page).to have_css("#{toc_heart(IMAGINE)}.song-played", visible: :all)
      expect(page).to have_css("#{toc_heart(IMAGINE)} .visually-hidden", text: 'Auf die Playlist: Imagine, gespielt', visible: :all)
      expect_heart(toc_heart(CONNELLS), pressed: true, count: '1.', visible: :all)
      expect_heart(toc_heart(RIPTIDE), pressed: true, count: '2.', visible: :all)
    end

    using_session(:host) do
      # The end only passed, and gone back up from: not played. Stayed at, a
      # while: played, without moving on
      page.execute_script('window.MULTIPLEX.playedAfter = 300')
      last = last_slide_of(3)
      page.execute_script("Reveal.slide(3, #{last}); Reveal.slide(3, #{last - 1})")
      wait_for_js("Reveal.getIndices().v === #{last - 1}")
      sleep 0.6
      expect(page).to have_no_css("#{toc_heart(CONNELLS)}.song-played", visible: :all)
      page.execute_script("Reveal.slide(3, #{last})")
      expect(page).to have_css("#{toc_heart(CONNELLS)}.song-played", visible: :all)
      expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «Riptide»')
      expect(page).to have_css("#{NEXT_BUTTON} .playlist-next-title[lang='en']") # in its own language
    end
    using_session(:guest) do
      expect(page).to have_css("#{toc_heart(CONNELLS)}.song-played", visible: :all)
      expect_heart(toc_heart(RIPTIDE), pressed: true, count: '1.', visible: :all)
    end

    using_session(:host) do
      # On to the last song left and played there: the playlist is through,
      # on its last slide and in a toast, for the whole room
      find(NEXT_BUTTON).click
      wait_for_js('Reveal.getIndices().h === 7')
      last = last_slide_of(7)
      page.execute_script("Reveal.slide(7, #{last})")
      expect(page).to have_css(DONE, text: 'Playlist fertig')
      expect(page).to have_css('#multiplex-toast.visible', text: 'Playlist fertig')
    end
    using_session(:guest) do
      expect(page).to have_css('#multiplex-toast.visible', text: 'Playlist fertig')
      expect(page).to have_css(DONE, text: 'Playlist fertig') # a follower is told too
    end

    using_session(:host) do
      # Repeated: from its end, on to the top of the list again, played anew
      after_the_list('Playlist wiederholen')
      expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «Imagine»')
      find(NEXT_BUTTON).click
      wait_for_js('Reveal.getIndices().h === 6')
      expect(slide_indices).to eq([6, 0])
    end
    using_session(:guest) do
      wait_for_js('Reveal.getIndices().h === 6')
      expect(page).to have_no_css("#{toc_heart(IMAGINE)}.song-played", visible: :all)
      expect_heart(toc_heart(IMAGINE), pressed: true, count: '1.', visible: :all)
      expect_heart(toc_heart(RIPTIDE), pressed: true, count: '3.', visible: :all)
    end

    using_session(:host) do
      # Emptied, the playlist is gone everywhere
      open_playlist_dialog
      within('#playlist-modal') { click_button('Playlist leeren') }
      expect(page).to have_css('#multiplex-toast.visible', text: 'Die Playlist ist leer')
      expect_heart(toc_heart(RIPTIDE), pressed: false, count: nil, visible: :all)
      open_playlist_dialog
      expect(page).to have_button('Playlist leeren', disabled: true) # nothing left to empty
      expect(page).to have_button('Kopieren', disabled: true) # nor to copy
      within('#playlist-modal') { click_button('Schliessen') }
    end
    using_session(:guest) do
      expect_heart(toc_heart(RIPTIDE), pressed: false, count: nil, visible: :all)
    end
  end

  it 'goes along the playlist first and, with the most wished after it, on to the guests’ wishes, the most wished first' do
    secret = nil
    using_session(:host) do
      visit FixtureBuilder::URL_PATH
      wait_for_reveal
      go_to_toc
      log_in_as_host
      secret = session_secret
      find(toc_heart(IMAGINE)).click
      find(toc_heart(CONNELLS)).click
    end

    using_session(:guest) do
      join_session(secret)
      go_to_toc
    end

    using_session(:host) do
      # Two guests' wishes, from a socket of their own (forceNew, so the
      # relay sees another client), each said every round as a tab does. Not
      # from the guest's tab: in the background its rounds are throttled, and
      # the host let its wishes lapse now and then
      page.execute_script(<<~JS)
        window._spy = io(window.MULTIPLEX.url, { forceNew: true });
        window._spy.on('connect', function() {
          setInterval(function() {
            [['spy1', ['#{RIPTIDE}', '#{CONNELLS}']], ['spy2', ['#{RIPTIDE}', '#{DREAM}']]].forEach(function (guest) {
              window._spy.emit('multiplex-statechanged', {
                type: 'wish', wishes: guest[1], from: guest[0],
                secret: window.MULTIPLEX.secret, socketId: window.MULTIPLEX.socketId
              });
            });
          }, 100);
        });
      JS
      expect_heart(toc_heart(RIPTIDE), pressed: false, count: 2)
      expect_heart(toc_heart(DREAM), pressed: false, count: 1)
      expect_heart(toc_heart(CONNELLS), pressed: true, count: 2)
      expect_heart(toc_heart(IMAGINE), pressed: true, count: 1)

      # Not started, browsing: a song's end has no way on
      to_the_end_of(5) # I Have a Dream
      expect(page).to have_no_css(NEXT_BUTTON)

      # Started, with the most wished after it: the playlist first, though
      # the room wishes 74-75 more than Imagine
      after_the_list('Meistgewünschte Lieder')
      open_playlist_dialog
      click_button('Playlist starten')
      wait_for_js('Reveal.getIndices().h === 6')
      expect(slide_indices).to eq([6, 0])
      to_the_end_of(6)
      expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «74-75»')
      find(NEXT_BUTTON).click
      wait_for_js('Reveal.getIndices().h === 3')
      expect(slide_indices).to eq([3, 0])
      # Through it: on to the guests' wishes, the most wished first, though
      # I Have a Dream comes first in the book
      to_the_end_of(3)
      expect(page).to have_css(DONE, text: 'Playlist fertig')
      expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «Riptide»')
      find(NEXT_BUTTON).click
      wait_for_js('Reveal.getIndices().h === 7')
      to_the_end_of(7)
      expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «I Have a Dream»')
      expect(page).to have_no_css(DONE) # no song of the playlist's
      # Played nothing: no live scroll reached an end
      expect(page).to have_no_css("#{toc_heart(CONNELLS)}.song-played", visible: :all)
    end

    using_session(:guest) do
      # The host's playlist runs for the whole room: a guest browsing on its
      # own is offered the way on as well
      to_the_end_of(6)
      expect(page).to have_css(NEXT_BUTTON, text: 'Nächstes Lied: «74-75»')
    end
  end
end
