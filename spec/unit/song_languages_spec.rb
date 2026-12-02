require 'nokogiri'
require_relative '../../lib/build_helpers'

RSpec.describe 'the languages of the songs' do
  include BuildHelpers

  describe '#song_lang' do
    it 'names the language of a song in another than the page\'s, and none for the page\'s own or one unknown' do
      expect(song_lang([%w[Sprache Englisch], %w[Genre Pop]])).to eq('en')
      expect(song_lang([%w[Genre Pop], ['Sprache', ' Italienisch ']])).to eq('it')
      expect(song_lang([%w[Sprache Spanisch]])).to eq('es')
      # The page's de-CH: no screen reader has a voice for Swiss German
      expect(song_lang([%w[Sprache Deutsch]])).to be_nil
      expect(song_lang([%w[Sprache Mundart]])).to be_nil
      expect(song_lang([%w[Sprache Andere]])).to be_nil
      expect(song_lang([%w[Genre Pop]])).to be_nil
      expect(song_lang(nil)).to be_nil
    end
  end

  describe '#inject_song_languages' do
    # The shape Pandoc gives the deck: the Introduction's stack first, then a
    # stack per song, its title slide (level1) and its sub-slides (level2)
    def stack(id, title, *slides)
      %(<section><section id="#{id}" class="title-slide slide level1"><h1>#{title}</h1></section>#{slides.join}</section>)
    end

    def slide(id, heading, body)
      %(<section id="#{id}" class="slide level2"><h2>#{heading}</h2>#{body}</section>)
    end

    let(:doc) do
      html = %(<div class="reveal"><div class="slides">) +
             stack('einleitung', 'Einleitung', slide('willkommen', 'Willkommen', '<p>Hello there</p>')) +
             stack('paper-boats', 'Paper Boats',
                   slide('infos-über-das-lied', 'Infos über das Lied', '<ul><li>Sprache: Englisch</li></ul>'),
                   slide('strophe-1', 'Strophe 1', '<p>Folding <code class="g">G</code> paper boats<br>down the river</p><ul><li>by the mill</li></ul>')) +
             stack('heimweg', 'Heimweg',
                   slide('refrain', 'Refrain', '<p>Über d Brugg is Dorf</p>')) +
             %(</div></div>)
      Nokogiri::HTML(inject_next_line_previews(inject_song_languages(html, tags: [[%w[Sprache Englisch]], [%w[Sprache Mundart]]])))
    end

    it "puts a song's language on its title and its lyrics, not on the song book's own words around them" do
      expect(doc.at_css('#paper-boats > h1')['lang']).to eq('en')
      expect(doc.css('#strophe-1 > p:not(.next-line), #strophe-1 > ul').map { |block| block['lang'] }).to eq(%w[en en])
      # The headings and the Infos slide stay the page's German
      expect(doc.css('#paper-boats ~ section h2, #infos-über-das-lied > ul').map { |el| el['lang'] }).to all(be_nil)
      # As does the preview's own wording: only the line it copies is English
      ending = doc.at_css('#strophe-1 > p.next-line')
      expect([ending['lang'], ending.text]).to eq([nil, 'Ende des Lieds'])
    end

    it 'leaves the Introduction and a song in the page\'s own language alone' do
      expect(doc.css('#einleitung ~ section *, #einleitung *, #heimweg *, #refrain *').map { |el| el['lang'] }.compact).to eq([])
    end

    it 'gives the next-line preview the line it copies in the song\'s language' do
      html = %(<div class="reveal"><div class="slides">) +
             stack('einleitung', 'Einleitung', slide('willkommen', 'Willkommen', '<p>Hello there</p>')) +
             stack('paper-boats', 'Paper Boats',
                   slide('intro', 'Intro', '<p><code class="g">G</code></p>'),
                   slide('strophe-1', 'Strophe 1', '<p>Folding <code class="g">G</code> paper boats<br>down the river</p>')) +
             %(</div></div>)
      preview = Nokogiri::HTML(inject_next_line_previews(inject_song_languages(html, tags: [[%w[Sprache Englisch]]]))).at_css('#intro > p.next-line')
      expect(preview.inner_html)
        .to eq('Danach: <span class="next-line-section">Strophe 1</span> - <span lang="en">Folding <code class="g">G</code> paper boats</span>...')
    end
  end
end
