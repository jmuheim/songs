require 'nokogiri'
require_relative '../../spec/support/fixture_builder'

GOLDEN_DIR = File.join(__dir__, '..', 'fixtures', 'golden')

RSpec.describe 'HTML golden files' do
  before(:all) { FixtureBuilder.build! }

  let(:doc)       { Nokogiri::HTML(File.read(FixtureBuilder::OUTPUT,       encoding: 'UTF-8')) }
  let(:print_doc) { Nokogiri::HTML(File.read(FixtureBuilder::PRINT_OUTPUT, encoding: 'UTF-8'), nil, 'UTF-8') }

  def golden(name)
    path = File.join(GOLDEN_DIR, name)
    raise "Golden file missing: #{path}\nRun `rake golden:update` to generate it." unless File.exist?(path)
    File.read(path, encoding: 'UTF-8')
  end

  it 'title slide HTML matches golden' do
    section = doc.at_css('section.deck-title-slide')
    expect(section.to_html + "\n").to eq(golden('title_slide.html'))
    # rename_title_slide_id drops the Pandoc-given id entirely — reveal.js's
    # hash routing otherwise pins "#/title-slide" into the URL forever after
    # it's first shown (decisions/2026-10-05-title-slide-id-replaced-with-a-class.md).
    expect(doc.at_css('#title-slide')).to be_nil
  end

  it 'TOC HTML matches golden' do
    section = doc.at_css('section#TOC')
    expect(section.to_html + "\n").to eq(golden('toc.html'))
  end

  it 'heads the TOC for a screen reader alone, and print.html not at all' do
    # Where the focus goes on the table of contents (screen-reader.js): the
    # one slide Pandoc gives no heading
    heading = doc.at_css('section#TOC > .slide-content > h1:first-child')
    expect(heading.text).to eq(BuildHelpers::TOC_HEADING)
    expect(heading['class']).to eq('visually-hidden')
    expect(print_doc.at_css('#TOC h1')).to be_nil
  end

  it 'tags each TOC entry with its Sprache/Genre/Gastgeber from its Infos-über-das-Lied section' do
    imagine  = doc.at_css('#TOC a[href="#/imagine---john-lennon"]').parent
    connells = doc.at_css('#TOC a[href="#/the-connells"]').parent
    across   = doc.at_css('#TOC a[href="#/across-the-universe---beatles"]').parent
    riptide  = doc.at_css('#TOC a[href="#/riptide---vance-joy"]').parent
    expect(imagine['data-sprache']).to    eq('Englisch')
    expect(imagine['data-genre']).to      eq('Pop')
    expect(imagine['data-gastgeber']).to  eq('Daniel')
    expect(connells['data-sprache']).to   eq('Deutsch')
    expect(connells['data-genre']).to     eq('Rock')
    expect(connells['data-gastgeber']).to eq('Josua')
    expect(across['data-gastgeber']).to   eq('Josua,Monika') # a comma-separated Gastgeber line splits into one value per name, rejoined here
    expect(riptide['data-gastgeber']).to  eq('Daniel')
  end

  it 'drops the Introduction from the TOC entirely — it has no song/tags behind it' do
    expect(doc.at_css('#TOC a[href="#/einleitung"]')).to be_nil
  end

  it 'splits a song\'s "Title - Artist" H1 into the title and a p.song-artist line, on both index and print' do
    [doc, print_doc].each do |page|
      section = page.at_css('section#riptide---vance-joy')
      expect(section.at_css('h1').text).to eq('Riptide')
      expect(section.at_css('p.song-artist').text).to eq('Vance Joy')
    end
  end

  it 'leaves a song with no artist in its H1 as a bare h1 (e.g. the Introduction)' do
    expect(doc.at_css('section#einleitung p.song-artist')).to be_nil
  end

  it 'renders the TOC entries as an <ol>, not a <ul>' do
    expect(doc.at_css('#TOC nav ol')).not_to be_nil
    expect(doc.at_css('#TOC nav ul')).to be_nil
  end

  it 'builds a Sprache and a Genre dropdown, each sorted with „Alle" first, plus a „Zurücksetzen" button' do
    sprache_options = doc.css('#toc-filter-sprache option').map { |o| o.text.strip }
    genre_options   = doc.css('#toc-filter-genre option').map { |o| o.text.strip }
    expect(sprache_options).to eq(['Alle', 'Deutsch', 'Englisch'])
    expect(genre_options).to   eq(['Alle', 'Mantra', 'Pop', 'Rock'])
    legend = doc.at_css('#toc-filter legend')
    expect(legend.text.strip).to eq('Filter')
    expect(legend['class']).to eq('visually-hidden')
    # With how many songs the list shows (5, „Lieder" for a screen reader alone),
    # and as built, with nothing filtered, disabled
    reset = doc.at_css('#toc-filter-reset')
    expect(reset.text.strip).to eq('Zurücksetzen (5 Lieder)')
    expect(reset.at_css('.toc-filter-noun')['class']).to include('visually-hidden')
    expect(reset).to have_attribute('disabled')
  end

  it 'puts the Gastgeber in a dialog of their own, opened by a "Lieder von" button in the bar' do
    button = doc.at_css('#toc-filter #toc-filter-gastgeber-open')
    expect(button['aria-haspopup']).to eq('dialog')
    expect(button.text.strip).to eq('Lieder von: Alle')
    expect(doc.at_css('#toc-filter input[type="checkbox"]')).to be_nil # nothing in the bar to overflow it

    dialog = doc.at_css('body > dialog#gastgeber-modal') # outside the slides, which reveal.js makes inert
    expect(dialog['aria-labelledby']).to eq('gastgeber-title')
    expect(dialog.at_css('#gastgeber-title').text.strip).to eq('Lieder von')
    group = dialog.at_css('div.toc-filter-checkboxes')
    expect(group['role']).to eq('group')
    expect(group['aria-labelledby']).to eq('gastgeber-title')
    checkboxes = group.css('input[type="checkbox"]')
    expect(checkboxes.map { |cb| cb['value'] }).to eq(%w[Daniel Josua Monika]) # sorted, unlike the single-select dropdowns
    expect(checkboxes).to all(satisfy { |cb| cb['checked'] }) # every host, until narrowed down
    expect(dialog.at_css('#gastgeber-ok').text.strip).to eq('OK')
  end

  it 'renders a hidden "no results" message after the TOC list, for the filter to reveal' do
    message = doc.at_css('#toc-filter-empty')
    expect(message.text.strip).to eq('Keine Ergebnisse, bitte Filter anpassen')
    expect(message['class']).to eq('toc-hidden')
  end

  it 'strips the Infos-über-das-Lied sections from print.html (tags, resources and fingerings are a screen feature)' do
    expect(print_doc.css('section[id^="infos-über-das-lied"]')).to be_empty
    expect(print_doc.at_css('#toc-filter')).to be_nil
  end

  it 'Infos über das Lied (merged with Spielhinweise) HTML matches golden: a dialog of its own, opened by ℹ️ on the title slide, not a sub-slide' do
    dialog = doc.at_css('body > dialog#info-across-the-universe---beatles')
    expect(dialog.to_html + "\n").to eq(golden('infos_ueber_das_lied.html'))
    expect(doc.at_css('section#across-the-universe---beatles button.song-info')['aria-controls']).to eq(dialog['id'])
    expect(doc.css('.slides section h2').map(&:text)).not_to include('Infos über das Lied')
  end

  it 'host modal HTML matches golden' do
    dialog = doc.at_css('dialog#host-modal')
    expect(dialog.to_html + "\n").to eq(golden('host_modal.html'))
  end

  it 'Imagine title slide HTML matches golden (title, artist and the ❤️)' do
    expect(doc.at_css('section#imagine---john-lennon').to_html + "\n").to eq(golden('imagine_title.html'))
  end

  it 'gives each song a ❤️ in its TOC row and on its title slide, under the same slug — not the Introduction, nor print.html' do
    toc = doc.css('#TOC ol li button.song-wish').map { |b| b['data-song'] }
    titles = doc.css('section.level1 button.song-wish').map { |b| b['data-song'] }
    expect(toc).to eq(%w[the-connells across-the-universe---beatles i-have-a-dream---abba imagine---john-lennon riptide---vance-joy])
    expect(titles).to eq(toc)
    expect(doc.at_css('section#einleitung button.song-wish')).to be_nil
    expect(doc.css('#TOC ol li button.song-wish').map { |b| b.parent.at_css('a')['href'] }).to eq(toc.map { |slug| "#/#{slug}" })
    expect(print_doc.css('button.song-wish')).to be_empty
  end

  # The controls wear the sprite's icons, not emoji, which every platform
  # draws in a style and colours of its own (lib/build_helpers.rb, icon; see
  # decisions/2026-12-02-the-controls-wear-svg-icons-not-emoji.md). The
  # songs' own words keep theirs: the deck's title, the Introduction's „🎤😍🎸🔥".
  it 'draws the controls with the icons of the sprite at the start of <body>, not with emoji' do
    [doc, print_doc].each do |page|
      expect(page.at_css('body').element_children.first['id']).to eq('icons')
      symbols = page.css('svg#icons > symbol').map { |symbol| "##{symbol['id']}" }
      expect(page.css('use').map { |use| use['href'] } - symbols).to be_empty # none missing
    end
    # On every corner button, in every button of the 🔥 dialog, on each song's
    # ❤️ (a ⭐ once wishes.js has a playlist to show), ℹ️, „Nächstes Lied" and
    # „Zum Inhaltsverzeichnis"
    { '#go-to-toc' => %w[book], '#fullscreen-toggle' => %w[arrows-maximize arrows-minimize],
      '#multiplex-status-button' => %w[campfire], '#open-settings' => %w[settings], '#scroll-resign' => %w[footsteps],
      '#live-toggle' => %w[rocket], '#show-qr' => %w[qrcode], '#session-join' => %w[ticket],
      '#host-login' => %w[key], '#session-leave' => %w[door-exit], '#session-end' => %w[flag],
      '#TOC button.song-wish' => %w[heart], 'section.level1 button.song-wish' => %w[heart],
      'section.level1 button.song-info' => %w[info-circle],
      'button.playlist-next' => %w[player-skip-forward], 'p.playlist-done' => %w[confetti],
      'button.playlist-toc' => %w[book],
      # ⚙️'s menu, the playlist's, a field's way on, and who scrolls; the
      # footsteps on whatever takes the scrolling or keeps it, so the one
      # who scrolls knows them again in the corner
      '#open-playlist' => %w[playlist], '#open-chords' => %w[guitar-pick], '#open-colors' => %w[palette],
      '#open-fonts' => %w[typography], '#open-background' => %w[photo], '#playlist-clear' => %w[trash],
      '#playlist-start' => %w[player-play], '#playlist-shuffle' => %w[arrows-shuffle],
      '#host-confirm' => %w[arrow-right], '#join-confirm' => %w[arrow-right],
      '#scroll-self' => %w[user], '#scroll-guest' => %w[users],
      '#guest-accept' => %w[footsteps], '#resign-keep' => %w[footsteps] }.each do |selector, icons|
      control = doc.at_css(selector)
      expect(control.css('svg.icon[aria-hidden="true"] > use').map { |use| use['href'] }).to eq(icons.map { |icon| "#icon-#{icon}" }), selector
    end
    # Where a dialog closes without a word of its own, a ✕ in its corner,
    # named in words for a screen reader (and for the specs' click_button)
    closes = { 'settings-modal' => 'Schliessen', 'multiplex-info-modal' => 'Schliessen', 'playlist-modal' => 'Schliessen',
               'host-modal' => 'Abbrechen', 'join-modal' => 'Abbrechen', 'scroll-choice-modal' => 'Abbrechen' }
    closes.each do |dialog, name|
      close = doc.css("##{dialog} button.dialog-close")
      expect(close.size).to eq(1), dialog
      expect(close.first.css('svg.icon > use').map { |use| use['href'] }).to eq(%w[#icon-x]), dialog
      expect(close.first.at_css('.visually-hidden').text).to eq(name), dialog
    end
    # A setting that is on or off is a switch
    %w[show-chords-checkbox chords-in-words-checkbox chord-fingerings-checkbox wish-mode background-parallax].each do |id|
      expect(doc.at_css("input##{id}[type='checkbox']")['role']).to eq('switch'), id
    end
    # Not one emoji left in what the page offers around the songs (its
    # scripts aside), nor in the buttons the build puts on the slides
    around = doc.xpath("//body//text()[not(ancestor::script) and not(ancestor::*[contains(concat(' ', @class, ' '), ' reveal ')])]")
    on_slides = doc.css('.reveal button.song-wish, .reveal button.song-info, .reveal button.playlist-next, .reveal button.playlist-toc, .reveal p.playlist-done').flat_map { |node| node.xpath('.//text()').to_a }
    expect((around.to_a + on_slides).map(&:text).join(' ')).not_to match(/\p{Extended_Pictographic}/)
    # The Introduction names ⚙️ by its icon, in print.html too
    [doc, print_doc].each do |page|
      line = page.css('section#willkommen li').find { |li| li.text.include?('Akkorde einblenden') }
      expect(line.css('svg.icon > use').map { |use| use['href'] }).to eq(%w[#icon-settings])
      expect(line.text.gsub(/\s+/, ' ').strip).to eq('Einstellungen: Akkorde einblenden, Vollbild, Playlist und mehr')
    end
  end

  # On a slow connection the page is what is waited for: its own code ships
  # in it, without the comments (without_comments), and only the two vendored
  # scripts are files of their own, loaded async. „Liederbuch lädt …" comes
  # before any of its code but the one line of its configuration, to show long
  # before the slides can.
  it 'ships its own code in the page without comments, the vendored scripts async, and says early that it is loading' do
    expect(doc.css('script[src]').map { |script| [File.basename(script['src']), script.has_attribute?('async')] })
      .to eq([['reveal.js', false], ['socket.io.js', true], ['qrcode.min.js', true]])
    doc.css('script:not([src])').each { |script| expect(script.text).not_to match(%r{^[ \t]*//}) }
    expect(doc.css('style').map(&:text).join).not_to include('/*')
    expect(doc.xpath('//comment()')).to be_empty

    html = File.read(FixtureBuilder::OUTPUT, encoding: 'UTF-8')
    loading = html.index('<p id="book-loading">Liederbuch lädt …</p>')
    expect(loading).not_to be_nil
    expect(html[html.index('<body>')...loading].scan('<script>').size).to eq(1) # window.MULTIPLEX
  end

  it 'Imagine Strophe 1 HTML matches golden' do
    imagine_title = doc.at_css('section#imagine---john-lennon')
    section = imagine_title
                .xpath('following-sibling::section[.//h2[normalize-space()="Strophe 1"]][1]')
                .first
    expect(section.to_html + "\n").to eq(golden('imagine_verse1.html'))
  end

  it 'Imagine Strophe 1 in print.html matches golden (verifies chord rendering survives print pipeline)' do
    imagine_title = print_doc.at_css('section#imagine---john-lennon')
    section = imagine_title
                .xpath('following-sibling::section[.//h2[normalize-space()="Strophe 1"]][1]')
                .first
    expect(section.to_html + "\n").to eq(golden('imagine_verse1_print.html'))
  end
end
