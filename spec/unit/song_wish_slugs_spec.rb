require 'nokogiri'
require_relative '../../lib/build_helpers'

# Each song's ⭐/❤️ stands twice, in its row of the table of contents
# (inject_toc_filter, from the entry's link) and on its title slide
# (inject_song_wishes, from the slide's id), under one slug: the playlist and
# the room's wishes count by it. See
# decisions/2026-11-11-guests-wish-for-songs-with-a-heart-counted-per-session.md.
RSpec.describe 'the slugs of the song wish buttons' do
  include BuildHelpers

  # As Pandoc writes them: the TOC's links percent-encoded, the ids not. The
  # first stack is the Introduction, and the TOC's first entry with it.
  DECK = <<~HTML.freeze
    <div class="reveal"><div class="slides">
    <section><section id="einleitung" class="title-slide slide level1"><h1>Einleitung</h1></section></section>
    <section id="TOC"><nav><ul>
    <li><a href="#/einleitung">Einleitung</a></li>
    <li><a href="#/abil%C3%BCte-am-z%C3%BCrisee---jakob-sp%C3%B6rri">Abilüte am Zürisee - Jakob Spörri</a></li>
    <li><a href="#/riptide---vance-joy">Riptide - Vance Joy</a></li>
    </ul></nav></section>
    <section><section id="abilüte-am-zürisee---jakob-spörri" class="title-slide slide level1"><h1>Abilüte am Zürisee</h1></section></section>
    <section><section id="riptide---vance-joy" class="title-slide slide level1"><h1>Riptide</h1></section></section>
    </div></div>
  HTML

  let(:doc) do
    html = inject_toc_filter(DECK, tags: [[%w[Sprache Mundart]], [%w[Sprache Englisch]]])
    Nokogiri::HTML(inject_song_wishes(html))
  end

  it 'are the same in the TOC as on the title slide, an umlaut included' do
    toc = doc.css('#TOC ol li button.song-wish').map { |b| b['data-song'] }
    titles = doc.css('section.level1 button.song-wish').map { |b| b['data-song'] }
    expect(toc).to eq(['abilüte-am-zürisee---jakob-spörri', 'riptide---vance-joy'])
    expect(titles).to eq(toc)
  end
end
