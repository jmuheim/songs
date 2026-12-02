require 'capybara/rspec'

# Exercises style/chords.js: clicking an inline chord badge opens a tooltip
# showing how to grip it, in the same "|E A D G B e|" tab notation used in the
# songs' own Spielhinweise legends, with a "|G C E A|" ukulele column from the
# built-in UKULELE_CHORDS dictionary beside it (side by side, not stacked —
# there's more horizontal than vertical room in a landscape slide).
#
# Fixture leverage: "Across the universe" ships a Spielhinweise legend with
#   F#m    |2=4=4=2=2=2|   (barre notation, "=")
#   (barré)|2 4 4 2 2 2|   (a "(…)" continuation line: names F#m(barré))
# while the built-in fallback dictionary has plain "2 4 4 2 2 2" for F#m — so a
# single F#m click proves the song's own voicing wins over the generic default,
# and a D click (absent from the legend) proves the fallback path. Since songs
# only ever document guitar voicings, F#m's ukulele column comes from the
# dictionary even though its guitar tab came from the legend — proving the two
# lookups are independent. Its Intro is a chord-only progression —
# [F#m(barré)] [X] [Baug] [A7sus4] — that reaches the three branches the verse
# can't: the "(…)" continuation name (which has no ukulele entry under that
# composed name, so no ukulele column shows, and the layout falls back to a
# single guitar-only column), the [X] special text, and the "no fingering on
# file" message for a chord in neither source.
RSpec.describe 'chord tooltips (style/chords.js)', :js, type: :feature do
  before(:all) do
    FixtureBuilder.build!
    FileServer.start
    Capybara.app_host = FileServer.url
  end

  # Across the universe → Strophe 1 (has D, F#m; its stack also holds the legend)
  VERSE_ID = 'strophe-1-1'.freeze

  before do
    visit FixtureBuilder::URL_PATH
    wait_for_reveal
  end

  def go_to(section_id)
    page.evaluate_script(<<~JS)
      (function () {
        var i = Reveal.getIndices(document.getElementById('#{section_id}'));
        Reveal.slide(i.h, i.v);
      })();
    JS
    wait_for_js("document.querySelector('section.present') && document.querySelector('section.present').id === '#{section_id}'")
  end

  # The Intro's section id is Pandoc-generated and depends on global heading
  # order, so navigate to it by the one chord only it carries: [X]. Not the
  # copy in the Infos slide's preview of the Intro's first line (.next-line),
  # which comes first in the document.
  def go_to_intro
    page.execute_script(<<~JS)
      (function () {
        var codes = document.querySelectorAll('.reveal code.x');
        for (var i = 0; i < codes.length; i++) {
          if (codes[i].textContent.trim() === 'X' && !codes[i].closest('.next-line')) {
            var idx = Reveal.getIndices(codes[i].closest('section.slide'));
            Reveal.slide(idx.h, idx.v);
            return;
          }
        }
      })();
    JS
    wait_for_js("!!document.querySelector('section.present code.x')")
  end

  def tooltip_tab
    page.evaluate_script("document.querySelector('#chord-tooltip .chord-tooltip-inner code').textContent")
  end

  describe 'verse chords' do
    before { go_to(VERSE_ID) }

    def click_chord(css, text)
      first("##{VERSE_ID} #{css}", text: text, exact_text: true).click
    end

    it "shows the fingering tab and prefers the song's own legend voicing over the fallback dictionary" do
      # Legend-documented chord: barre voicing straight from the Spielhinweise block.
      # Pinned in full, not just `include` — the point of this layout is that
      # the two columns line up, and a loose substring check can't catch a
      # misaligned pipe or a wrong gap between them.
      click_chord('code.f', 'F#m')
      expect(page).to have_visible('#chord-tooltip')
      expect(page).to have_css('button.chord-active > code.f', text: 'F#m')
      # The tab reads at the chord's size on screen — its font size times the
      # slide's fit, a transform that getComputedStyle leaves out — or smaller
      # only where it must shrink to fit chords.js's 70% x 45% of the screen,
      # which it then fills (as here: this slide's fit is large).
      on_screen, tab, fill = page.evaluate_script(<<~JS)
        (function () {
          var chord = document.querySelector('button.chord-active');
          var tooltip = document.getElementById('chord-tooltip');
          var scale = chord.getBoundingClientRect().height / chord.offsetHeight;
          return [parseFloat(getComputedStyle(chord).fontSize) * scale,
                  parseFloat(tooltip.querySelector('.chord-tooltip-inner').style.fontSize),
                  Math.max(tooltip.offsetWidth / (innerWidth * 0.7 - 24), tooltip.offsetHeight / (innerHeight * 0.45 - 24))];
        })()
      JS
      expect(tab).to be_within(0.5).of(on_screen).or(be < on_screen)
      expect(fill).to be_within(0.03).of(1) if tab < on_screen - 0.5
      # Guitar column: the legend's barre voicing ("2=4=4=2=2=2"), not the
      # plain "2 4 4 2 2 2" fallback. Ukulele column (no chord name of its
      # own — the guitar column already carries it): no per-song legend
      # exists for ukulele, so it's always the dictionary's "2 1 2 0" — even
      # here, where the guitar tab beside it came from the legend.
      expect(tooltip_tab).to eq(
        "    Gitarre:       Ukulele:\n" \
        "    |E A D G B e|  |G C E A|\n" \
        "    |-----------|  |-------|\n" \
        "F#m |2=4=4=2=2=2|  |2 1 2 0|"
      )

      # Chord absent from the legend: falls back to the built-in dictionary
      # for both columns, and switching chords moves the active marker.
      click_chord('code.d', 'D')
      expect(page).to have_css('button.chord-active > code.d', text: 'D')
      expect(page).to have_no_css('button.chord-active > code.f')
      expect(tooltip_tab).to eq(
        "  Gitarre:       Ukulele:\n" \
        "  |E A D G B e|  |G C E A|\n" \
        "  |-----------|  |-------|\n" \
        "D |x x 0 2 3 2|  |2 2 2 0|"
      )

      # A chord is a real <button>: Tab reaches it, Enter opens it, Space
      # closes it again — and does not turn the page
      find("##{VERSE_ID} h2").click
      expect(page).not_to have_visible('#chord-tooltip')
      chord_focused = "document.activeElement.matches('button.chord')"
      30.times { break if page.evaluate_script(chord_focused); press(:tab) }
      expect(page.evaluate_script(chord_focused)).to be true
      # Its ring goes around its pill (the <code> inside the button) and wears
      # the slide titles' colour, not the chord's black text colour, over a
      # band of the background (#111), so the word before the chord doesn't
      # show between ring and pill; a chord under the mouse wears the same
      # one. It is raised above its line: the pill is an inline-block, painted
      # with its line's text, and the word after it was drawn over its ring.
      ring = "(function (el) { var s = getComputedStyle(el); return [s.boxShadow, s.position, s.zIndex].join(' / '); })"
      focus_ring = page.evaluate_script("#{ring}(document.activeElement.querySelector('code'))")
      title_color = page.evaluate_script("getComputedStyle(document.querySelector('##{VERSE_ID} h2')).color")
      expect(title_color).not_to eq('rgb(255, 255, 255)')
      expect(focus_ring).to eq("rgb(17, 17, 17) 0px 0px 0px 2px, #{title_color} 0px 0px 0px 5px / relative / 1")
      all("##{VERSE_ID} p:not(.next-line) button.chord").last.hover
      expect(page.evaluate_script("#{ring}(document.querySelector('##{VERSE_ID} button.chord:hover > code'))")).to eq(focus_ring)
      press(:enter)
      expect(page).to have_visible('#chord-tooltip')
      expect(page).to have_css("##{VERSE_ID} button.chord[aria-expanded='true']")
      # The focus is in it, on its ✕, which the keyboard's focus shows
      expect(page.evaluate_script('document.activeElement.className')).to eq('chord-tooltip-close')
      expect(page.evaluate_script("document.querySelector('.chord-tooltip-close').getBoundingClientRect().width")).to be > 1
      press(:space)
      expect(page).not_to have_visible('#chord-tooltip')
      expect(page.evaluate_script("document.activeElement.getAttribute('aria-expanded')")).to eq('false') # back on the chord
      expect(page).to have_css('section.present#' + VERSE_ID)
    end

    it "treats the chords in the slide's next-line preview like any other, with the fingering at the lyrics' size" do
      # The slide ends on a preview of the Refrain's first line, its D included.
      # The preview is set at 0.6em; its chord's fingering must not be. On a
      # desktop both fingerings are large enough to hit chords.js's cap (70% x
      # 45% of the screen) and would come out the same either way; on a
      # phone-sized screen the preview's would fall short of it.
      fit = "document.querySelector('##{VERSE_ID} > .slide-content').style.transform"
      desktop_fit = page.evaluate_script(fit)
      page.driver.browser.resize(width: 400, height: 800)
      wait_for_js("#{fit} !== #{desktop_fit.to_json}")
      expect(page.evaluate_script(fit)).not_to eq(desktop_fit)
      finish_next_line_fade

      sizes = ['p:not(.next-line)', '.next-line'].map do |where|
        chord = first("##{VERSE_ID} #{where} button.chord", text: 'D', exact_text: true)
        chord.click
        expect(page).to have_visible('#chord-tooltip')
        expect(tooltip_tab).to end_with('D |x x 0 2 3 2|  |2 2 2 0|')
        size = page.evaluate_script("parseFloat(document.querySelector('.chord-tooltip-inner').style.fontSize)")
        chord.click
        expect(page).not_to have_visible('#chord-tooltip')
        size
      end
      expect(sizes.last).to be_within(0.5).of(sizes.first)
    ensure
      page.driver.browser.resize(width: 1280, height: 800)
    end

    it 'closes on re-click, outside click, Escape (without toggling Reveal overview), and slide change' do
      # Not read out as it appears: a dialog the focus goes into, to its ✕,
      # for a screen reader to go through a string at a time, to the OK at
      # its end, which takes the focus back to the chord. The tab is for the
      # eye; ✕ and OK are unseen until the keyboard's focus is on them
      click_chord('code.d', 'D')
      expect(page).to have_css('#chord-tooltip[role="dialog"][aria-label="Details zu Akkord D major"]')
      expect(page.evaluate_script('document.activeElement.className')).to eq('chord-tooltip-close')
      expect(page.evaluate_script("document.querySelector('.chord-tooltip-close').getBoundingClientRect().width")).to be <= 1
      expect(page).to have_css('#chord-tooltip pre[aria-hidden="true"]')
      spoken = page.all('#chord-tooltip .visually-hidden li', visible: :all).map { |li| li.text(:all) }
      expect(spoken).to eq(['low E: muted', 'A: muted', 'D: open', 'G: fret 2', 'B: fret 3', 'high E: fret 2', # x x 0 2 3 2
                            'G: fret 2', 'C: fret 2', 'E: fret 2', 'A: open'])                                  # 2 2 2 0
      page.execute_script("document.querySelector('.chord-tooltip-ok').click()")
      expect(page).not_to have_visible('#chord-tooltip')
      expect(page.evaluate_script("document.activeElement.matches('button.chord') && document.activeElement.textContent.trim()")).to eq('D')

      # Re-clicking the same chord toggles it closed.
      click_chord('code.d', 'D')
      expect(page).to have_visible('#chord-tooltip')
      click_chord('code.d', 'D')
      expect(page).not_to have_visible('#chord-tooltip')

      # Clicking a non-chord element dismisses it.
      click_chord('code.d', 'D')
      expect(page).to have_visible('#chord-tooltip')
      find("##{VERSE_ID} h2").click
      expect(page).not_to have_visible('#chord-tooltip')

      # Escape closes the tooltip and is swallowed before Reveal's overview toggle.
      click_chord('code.d', 'D')
      expect(page).to have_visible('#chord-tooltip')
      find('body').send_keys(:escape)
      expect(page).not_to have_visible('#chord-tooltip')
      expect(page.evaluate_script('Reveal.isOverview()')).to be false

      # A slide change dismisses any open tooltip rather than leaving it stranded.
      click_chord('code.d', 'D')
      expect(page).to have_visible('#chord-tooltip')
      page.evaluate_script('Reveal.next()')
      expect(page).not_to have_visible('#chord-tooltip')
    end
  end

  describe 'special and undocumented chords' do
    before { go_to_intro }

    def click_intro_chord(css, text)
      find('section.present ' + css, text: text, exact_text: true).click
    end

    it 'shows the [X] percussive hint text instead of a fret diagram' do
      click_intro_chord('code.x', 'X')
      expect(page).to have_visible('#chord-tooltip')
      expect(tooltip_tab).to eq('X: Stop playing / percussive hit — no chord')
    end

    it 'says so when a chord is in neither the legend nor the fallback dictionary' do
      click_intro_chord('code.b', 'Baug')
      expect(page).to have_visible('#chord-tooltip')
      expect(tooltip_tab).to eq('Baug: kein Griffbild hinterlegt')
    end

    it 'assembles a chord name from a "(…)" continuation line in the legend' do
      # F#m(barré) exists only because the legend's "(barré)" line inherits the
      # base name of the F#m line above it; both its voicing and its note show.
      # That composed name has no entry of its own in the ukulele dictionary
      # (only plain "F#m" does), so the layout falls back to a single
      # guitar-only column instead of the usual two side by side.
      click_intro_chord('code.f', 'F#m(barré)')
      expect(page).to have_visible('#chord-tooltip')
      expect(tooltip_tab).to eq(
        "           Gitarre:\n" \
        "           |E A D G B e|\n" \
        "           |-----------|\n" \
        "F#m(barré) |2 4 4 2 2 2|\n" \
        "\n" \
        "open-position shape"
      )
    end
  end
end
