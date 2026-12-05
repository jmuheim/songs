require 'nokogiri'
require_relative '../../lib/build_helpers'

RSpec.describe 'inject_next_song_buttons' do
  include BuildHelpers

  # The shape inject_next_line_previews leaves a song in: a stack <section>
  # with its title slide (level1) and its sub-slides (level2), each sung one
  # ending on its preview, inside div.slides. The first stack is always the
  # Introduction.
  def deck(*stacks)
    %(<div class="reveal"><div class="slides">#{stacks.join}</div></div>)
  end

  INTRO_STACK = <<~HTML.freeze
    <section>
    <section id="einleitung" class="title-slide slide level1"><h1>Einleitung</h1></section>
    <section id="willkommen" class="slide level2"><h2>Willkommen</h2><p>Hello</p></section>
    </section>
  HTML

  SONG_STACK = <<~HTML.freeze
    <section>
    <section id="riptide" class="title-slide slide level1"><h1>Riptide</h1></section>
    <section id="intro" class="slide level2"><h2>Intro</h2><p>Am G</p><p class="next-line">Danach: …</p></section>
    <section id="refrain" class="slide level2"><h2>Refrain</h2><p>Lady</p><p class="next-line next-line-end">Ende des Lieds</p></section>
    <section id="infos-über-das-lied" class="slide level2"><h2>Infos über das Lied</h2><ul><li>Sprache: Englisch</li></ul></section>
    </section>
  HTML

  let(:doc) { Nokogiri::HTML(inject_next_song_buttons(deck(INTRO_STACK, SONG_STACK))) }

  it 'puts „Playlist fertig“ on the last sung slide of a song, after its „Ende des Lieds“, as hidden, for the script to show where the list runs out' do
    done = doc.css('p.playlist-done')
    expect(done.size).to eq(1)
    expect(done.first.parent['id']).to eq('refrain') # not the Infos slide, though it comes later here
    expect(done.first.previous_element['class']).to eq('next-line next-line-end')
    expect(done.first.key?('hidden')).to be true
    expect(done.first.text).to eq(' Playlist fertig')
    expect(done.first.at_css('svg.icon[aria-hidden="true"] use')['href']).to eq('#icon-confetti')
  end

  it 'puts one hidden button right after it, for the script to fill in with the next song while a playlist runs' do
    buttons = doc.css('button.playlist-next')
    expect(buttons.size).to eq(1)
    button = buttons.first
    expect(button.previous_element['class']).to eq('playlist-done')
    expect(button['type']).to eq('button')
    expect(button.key?('hidden')).to be true
    expect(button.at_css('.playlist-next-title').text).to eq('')
    expect(button.text).to eq(' Nächstes Lied: «»')
    expect(button.at_css('svg.icon[aria-hidden="true"] use')['href']).to eq('#icon-player-skip-forward')
  end

  it 'puts „Zum Inhaltsverzeichnis“ last, as hidden, the way on where the playlist ends there' do
    toc = doc.css('button.playlist-toc')
    expect(toc.size).to eq(1)
    expect(toc.first.previous_element['class']).to eq('playlist-next')
    expect(toc.first.next_element).to be_nil
    expect(toc.first['type']).to eq('button')
    expect(toc.first.key?('hidden')).to be true
    expect(toc.first.text).to eq(' Zum Inhaltsverzeichnis')
    expect(toc.first.at_css('svg.icon[aria-hidden="true"] use')['href']).to eq('#icon-book')
  end

  it 'leaves the Introduction alone, which is no song' do
    expect(doc.css('section#willkommen button.playlist-next')).to be_empty
    expect(doc.css('section#willkommen p.playlist-done')).to be_empty
    expect(doc.css('section#willkommen button.playlist-toc')).to be_empty
  end
end
