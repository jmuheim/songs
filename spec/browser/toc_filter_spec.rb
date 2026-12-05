require 'capybara/rspec'

# The table of contents carries a Sprache/Genre/Gastgeber filter (built by
# inject_toc_filter in lib/build_helpers.rb, wired by style/toc-filter.js).
# The fixture songs are tagged so that Deutsch = {74-75} and Englisch ⊇
# {Across, I Have a Dream, Imagine} are disjoint, and likewise Rock = {74-75}
# and Pop = exactly those same three — a clean test of single-select
# filtering within a category and AND across categories. Riptide
# (Englisch/Mantra) is the fixture for split_song_artist's "Title - Artist"
# H1 (see spec/unit/split_song_artist_spec.rb); it's Englisch too but tagged
# with its own Genre so it never joins the Pop/Rock sets above. Gastgeber
# itself is Josua = {74-75, Across}, Monika = {Across, I Have a Dream},
# Daniel = {Imagine, Riptide} — Josua and Monika overlap on Across so
# checking both exercises the OR combination, and Daniel is disjoint from
# both.
RSpec.describe 'TOC tag filter', :js, type: :feature do
  before(:all) do
    FixtureBuilder.build!
    FileServer.start
    MultiplexServer.start
    Capybara.app_host = FileServer.url
  end

  before do
    visit FixtureBuilder::URL_PATH
    wait_for_reveal
    click_link 'Inhaltsverzeichnis' # the 📖 control → #/1
    expect(page).to have_css('#TOC.present')
  end

  # The TOC entries the filter leaves showing
  VISIBLE_ENTRY = '#TOC nav li:not(.toc-hidden) a'.freeze

  # Their titles, whitespace-normalised. Not for "none left": all() waits the
  # full default_max_wait_time for a first match; use have_no_css(VISIBLE_ENTRY).
  def visible_entries
    all(VISIBLE_ENTRY, visible: :all).map { |a| a.text.gsub(/\s+/, ' ').strip }
  end

  it 'offers a Sprache and a Genre dropdown, both unset, under a visually-hidden "Filter" legend' do
    aggregate_failures do
      within '#toc-filter' do
        expect(page).to have_css('legend.visually-hidden', text: 'Filter', visible: :all) # reaches a screen reader, not the screen
        expect(page).to have_select('Sprache', options: ['Alle', 'Deutsch', 'Englisch'])
        expect(page).to have_select('Genre', options: ['Alle', 'Mantra', 'Pop', 'Rock'])
        expect(page).to have_select('Sprache', selected: 'Alle')
        expect(page).to have_select('Genre', selected: 'Alle')
        # How many songs the list shows, „Zurücksetzen (5)" to the eye; and
        # with nothing filtered, nothing to reset
        expect(page).to have_button('Zurücksetzen (5 Lieder)', disabled: true)
      end
      expect(visible_entries).to include('74-75 - The Connells') # nothing hidden yet
      # The Introduction isn't a song and carries no tags — the build drops it
      # from the TOC entirely rather than just excluding it from the filter.
      within '#TOC nav' do
        expect(page).to have_no_link('Einleitung')
      end
      expect(page).to have_css('#TOC nav ol') # an ordered list, not a <ul>
      expect(page).to have_no_css('#TOC nav ul')
    end
  end

  # The Gastgeber are a „Lieder von" button in the bar, whose dialog holds the
  # checkboxes; they filter at once, so the dialog can stay open or be closed
  def open_gastgeber
    click_button 'Lieder von'
    expect(page).to have_css('#gastgeber-modal[open]')
  end

  def close_gastgeber
    within('#gastgeber-modal') { click_button 'OK' }
    expect(page).to have_no_css('#gastgeber-modal[open]')
  end

  it 'offers the Gastgeber in a dialog of their own, all checked, with "Alle" on the button' do
    expect(page).to have_css('#toc-filter #toc-filter-gastgeber-open', text: 'Lieder von: Alle')
    expect(page).to have_no_css('#toc-filter input[type="checkbox"]') # nothing in the bar to overflow it
    expect(page).to have_no_css('#gastgeber-modal[open]')
    open_gastgeber
    within '#gastgeber-modal' do
      expect(page).to have_css('h2', text: 'Lieder von')
      expect(page).to have_checked_field('Daniel')
      expect(page).to have_checked_field('Josua')
      expect(page).to have_checked_field('Monika')
      expect(page).to have_no_css('input[disabled]') # a filter of one's own, outside a session
    end
  end

  it 'names the checked Gastgeber on the button' do
    open_gastgeber
    uncheck 'Daniel'
    close_gastgeber
    expect(page).to have_css('#toc-filter-gastgeber-open', text: 'Lieder von: Josua, Monika')
    open_gastgeber
    check 'Daniel'
    close_gastgeber
    expect(page).to have_css('#toc-filter-gastgeber-open', text: 'Lieder von: Alle')
  end

  it 'filters to songs naming any checked Gastgeber (OR), ANDed with Sprache/Genre' do
    open_gastgeber
    uncheck 'Daniel'
    uncheck 'Monika'
    # Josua = {74-75, Across the universe}
    expect(visible_entries).to contain_exactly('74-75 - The Connells', 'Across the universe - Beatles')
    expect(page).to have_css('#TOC.present') # a checkbox change must not navigate the deck

    check 'Monika'
    # Josua ∪ Monika = {74-75, Across the universe, I Have a Dream}
    expect(visible_entries).to contain_exactly(
      '74-75 - The Connells', 'Across the universe - Beatles', 'I Have a Dream - ABBA'
    )
    close_gastgeber # a modal dialog makes the bar behind it inert

    select 'Englisch', from: 'Sprache'
    # ANDed with Sprache: Englisch drops 74-75 (Deutsch), leaving the two Englisch hosts of Josua/Monika.
    expect(visible_entries).to contain_exactly('Across the universe - Beatles', 'I Have a Dream - ABBA')

    select 'Alle', from: 'Sprache'
    open_gastgeber
    check 'Daniel'
    check 'Josua'
    check 'Monika'
    close_gastgeber
    expect(visible_entries).to include('74-75 - The Connells') # filters cleared, back to everything
  end

  it 'checks every Gastgeber again on „Zurücksetzen"' do
    open_gastgeber
    uncheck 'Josua'
    uncheck 'Monika'
    close_gastgeber
    expect(visible_entries).to eq(['Imagine - John Lennon', 'Riptide - Vance Joy']) # Daniel's
    expect(page).to have_button('Zurücksetzen (2 Lieder)', disabled: false) # a Gastgeber unticked is a filter too

    click_button 'Zurücksetzen'
    expect(page).to have_css(VISIBLE_ENTRY, count: 5, visible: :all)
    expect(page).to have_button('Zurücksetzen (5 Lieder)', disabled: true)
    expect(page).to have_css('#toc-filter-gastgeber-open', text: 'Lieder von: Alle')
    open_gastgeber
    expect(page).to have_checked_field('Josua')
    expect(page).to have_checked_field('Monika')
  end

  it 'shows nothing, and says so, with no Gastgeber checked' do
    open_gastgeber
    %w[Daniel Josua Monika].each { |name| uncheck name }
    # Not said behind the open dialog, where a screen reader wouldn't hear it,
    # but as it closes
    expect(page).to have_no_css('#multiplex-toast.visible', visible: :all)
    close_gastgeber
    expect(page).to have_css('#multiplex-toast.visible', text: 'Keine Lieder gefunden')
    expect(page).to have_no_css(VISIBLE_ENTRY)
    expect(page).to have_css('#toc-filter-empty', text: 'Keine Ergebnisse')
    expect(page).to have_css('#toc-filter-gastgeber-open', text: 'Lieder von: Niemand')
  end

  it 'filters to the selected Sprache, and restores everything on "Alle", without paging the deck' do
    select 'Deutsch', from: 'Sprache'
    expect(visible_entries).to eq(['74-75 - The Connells']) # Deutsch = {74-75}
    expect(page).to have_button('Zurücksetzen (1 Lied)', disabled: false)
    # How many are left, for the eye and for a screen reader (the toast is
    # a live region)
    expect(page).to have_css('#multiplex-toast.visible', text: '1 Lied gefunden')
    # A pill centred at the bottom, its words with it (mobile_spec.rb: clear
    # of 🔥 and ⚙️)
    toast_edges = page.evaluate_script(<<~JS)
      (function (r) { return [r.left, document.documentElement.clientWidth - r.right] })(document.getElementById('multiplex-toast').getBoundingClientRect())
    JS
    expect(toast_edges.first).to be > 0
    expect(toast_edges.first).to be_within(1).of(toast_edges.last)
    expect(page).to have_css('#TOC.present') # a select change must not navigate the deck

    select 'Alle', from: 'Sprache'
    expect(visible_entries).to include('Imagine - John Lennon')
    expect(page).to have_button('Zurücksetzen (5 Lieder)', disabled: true) # back to no filter, by hand
  end

  it 'combines Sprache and Genre with AND, and shows a "no results" message for an empty intersection' do
    select 'Englisch', from: 'Sprache'
    select 'Pop', from: 'Genre'
    # Englisch ∩ Pop = the three Pop songs; 74-75 is Deutsch/Rock, so it drops out.
    expect(visible_entries).to contain_exactly(
      'Across the universe - Beatles',
      'I Have a Dream - ABBA',
      'Imagine - John Lennon'
    )
    expect(page).to have_css('#multiplex-toast.visible', text: '3 Lieder gefunden')
    expect(page).to have_no_css('#toc-filter-empty', visible: :visible)

    select 'Rock', from: 'Genre'
    # Englisch ∩ Rock is empty — 74-75 (the only Rock song) is Deutsch, not Englisch.
    expect(page).to have_no_css(VISIBLE_ENTRY, visible: :all)
    expect(page).to have_css('#toc-filter-empty', text: 'Keine Ergebnisse, bitte Filter anpassen')
    expect(page).to have_css('#multiplex-toast.visible', text: 'Keine Lieder gefunden')

    select 'Pop', from: 'Genre'
    expect(page).to have_no_css('#toc-filter-empty', visible: :visible) # results again, message gone
  end

  it 'hides untagged entries while filtering and restores them with „Zurücksetzen", by the keyboard too' do
    select 'Pop', from: 'Genre'
    expect(visible_entries).not_to include('74-75 - The Connells')  # Rock only, no Pop
    expect(visible_entries.size).to eq(3)

    # By the keyboard. Focused from script: Cuprite's send_keys would click it
    # first, and a mouse's click leaves a focus Space doesn't keep
    page.execute_script("document.getElementById('toc-filter-reset').focus()")
    expect(active_element_id).to eq('toc-filter-reset')
    press(:enter)
    expect(visible_entries).to include('74-75 - The Connells')
    expect(page).to have_select('Sprache', selected: 'Alle')
    expect(page).to have_select('Genre', selected: 'Alle')
    # Disabled now, the button would have left the focus nowhere, from where
    # Space pages the deck: it goes on to the bar's first control
    expect(page).to have_button('Zurücksetzen', disabled: true)
    expect(active_element_id).to eq('toc-filter-sprache')
  end

  it 'stays visible (sticky) even once the list has scrolled past a full screen' do
    expect(page.evaluate_script("getComputedStyle(document.getElementById('toc-filter')).position")).to eq('sticky')
    expect(page.evaluate_script("getComputedStyle(document.getElementById('toc-filter')).top")).to eq('0px')

    # The fixture book has only 5 entries, too short to overflow the window at
    # its default size — shrink it so the list overflows a single screen, the
    # condition that actually exercises stickiness. #TOC's present slide is
    # display:flex, and flex's default align-items:stretch used to cap
    # .slide-content at the viewport height; position:sticky only sticks
    # within its containing block, so past that cap the filter just scrolled
    # away with everything else instead of staying put (see night.css and the
    # decision log for the fix).
    begin
      page.driver.browser.resize(width: 1280, height: 100)
      page.evaluate_script("window.dispatchEvent(new Event('resize'))") # Cuprite's resize doesn't fire the browser event
      page.evaluate_script("document.getElementById('TOC').scrollTop = 999")
      expect(page.evaluate_script("document.getElementById('toc-filter').getBoundingClientRect().top")).to eq(0)
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end
  end

  it 'keeps the TOC at a constant ~90% width and fades out an overflowing title at the end of its row' do
    ol_width, nav_width = page.evaluate_script(<<~JS)
      [
        document.querySelector('#TOC nav ol').getBoundingClientRect().width,
        document.querySelector('#TOC nav').getBoundingClientRect().width
      ]
    JS
    expect(ol_width.to_f / nav_width).to be_within(0.01).of(0.9)

    # No numbers, and no room left for them: the list is centred
    marker, left_gap, right_gap = page.evaluate_script(<<~JS)
      (function() {
        var ol = document.querySelector('#TOC nav ol').getBoundingClientRect();
        var nav = document.querySelector('#TOC nav').getBoundingClientRect();
        return [getComputedStyle(document.querySelector('#TOC nav ol')).listStyleType, ol.left - nav.left, nav.right - ol.right];
      })()
    JS
    expect(marker).to eq('none')
    expect(left_gap).to be_within(1).of(right_gap)

    # A title wider than its row is cut, not wrapped, and fades out at the
    # row's end, under its ⭐, in the list's own background instead of ending
    # in "…"
    link_style, fade, list_background = page.evaluate_script(<<~JS)
      (function() {
        var li = document.querySelector('#TOC nav ol li');
        var cs = getComputedStyle(li.querySelector('a'));
        var star = getComputedStyle(li.querySelector('button.song-wish'));
        return [[cs.whiteSpace, cs.overflow, cs.textOverflow],
                [star.display, star.position, star.right, star.backgroundImage],
                getComputedStyle(document.body).backgroundColor];
      })()
    JS
    expect(link_style).to eq(%w[nowrap hidden clip])
    expect(fade[0..2]).to eq(%w[flex absolute 0px])
    expect(fade[3]).to start_with('linear-gradient').and include(list_background)
  end
end
