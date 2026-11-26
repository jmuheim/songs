require 'nokogiri'
require 'open3'
require 'tmpdir'
require_relative '../../lib/word_export'

RSpec.describe WordExport do
  let(:song) do
    <<~MD
      # Riptide - Vance Joy

      ## Infos über das Lied

      - Sprache: Englisch
      - Genre: Pop
      - [Tab-Quelle](https://example.com/tab)

      ## Spielhinweise

      ```
      Am |x 0 2 2 1 0|
      ```

      ## Strophe 1

      I was [Am] scared of [G] dentists
      and the [C] dark

      I was [Am] scared of pretty [G7] girls
    MD
  end

  def document(*songs)
    doc = Nokogiri::XML(described_class.document_xml(songs)) { |config| config.strict }
    doc.remove_namespaces!
    doc
  end

  def stanza(text)
    document("# Lied\n\n## Strophe 1\n\n#{text}\n").xpath('//body/p[not(pPr/pStyle)]')
  end

  def text(node)
    node.xpath('.//t').map(&:text).join
  end

  def styled(doc, style)
    doc.xpath("//p[pPr/pStyle/@val='#{style}']").map { |p| text(p) }
  end

  it 'leaves out the Infos über das Lied and Spielhinweise sections, as print.html does' do
    doc = document(song)
    expect(styled(doc, 'Heading2')).to eq(['Strophe 1'])
    expect(text(doc)).not_to include('Sprache', 'Tab-Quelle', 'x 0 2')
  end

  it 'splits the H1 into the title and, below it, the artist' do
    doc = document(song)
    expect(styled(doc, 'Heading1')).to eq(['Riptide'])
    expect(styled(doc, 'Interpret')).to eq(['Vance Joy'])
  end

  it 'gives a song without an artist its title alone' do
    doc = document("# Guggisbergerlied\n\n## Strophe 1\n\nSisch [Am] äben\n")
    expect(styled(doc, 'Heading1')).to eq(['Guggisbergerlied'])
    expect(styled(doc, 'Interpret')).to be_empty
  end

  it 'starts every song but the first on a page of its own' do
    doc = document(song, song)
    breaks = doc.xpath("//p[pPr/pStyle/@val='Heading1']").map { |p| !p.at_xpath('pPr/pageBreakBefore').nil? }
    expect(breaks).to eq([false, true])
  end

  it 'shades a chord in the style of its letter, padded with no-break spaces' do
    runs = stanza('I was [Am] scared of [G7] den[C]tists').first.xpath('r')
    chords = runs.select { |r| r.at_xpath('rPr/rStyle') }
    expect(chords.map { |r| r.at_xpath('rPr/rStyle')['val'] }).to eq(%w[AkkordA AkkordG AkkordC])
    expect(chords.map { |r| text(r) }).to eq([" Am ", " G7 ", " C "])
    expect(runs.map { |r| text(r).delete("\u00a0").strip }).to eq(['I was', 'Am', 'scared of', 'G7', 'den', 'C', 'tists'])
  end

  it 'reads chords as the song book does: a link, or a word in lowercase, is no chord' do
    p = stanza('Sing [Lied](https://example.com) and [x] [Am]').first
    expect(text(p)).to eq("Sing Lied and [x]  Am ")
    expect(p.xpath('r/rPr/rStyle').map { |s| s['val'] }).to eq(['AkkordA'])
  end

  it 'gives a chord whose letter has no colour in the song book a neutral one' do
    expect(stanza('[N.C.]').first.at_xpath('r/rPr/rStyle')['val']).to eq('AkkordX')
  end

  it 'keeps each line of a stanza with the next, and sets the stanzas apart' do
    lines = stanza("[C] one\n[G] two\n\n[Am] three")
    expect(lines.map { |p| !p.at_xpath('pPr/keepNext').nil? }).to eq([true, false, false])
    expect(lines.map { |p| p.at_xpath('pPr/spacing')&.[]('before') }).to eq([nil, nil, '160'])
  end

  it 'carries italics, bold and strikethrough across lines' do
    lines = stanza("_Chline/Grosse,\nDicke/Dünne..._ ~~one more time~~ **I must\nconfess**")
    italic, rest = lines.map { |p| p.xpath('r') }
    expect(italic.first.at_xpath('rPr/i')).not_to be_nil
    expect(rest.map { |r| [text(r), r.xpath('rPr/*').map(&:name)] }).to eq([
      ['Dicke/Dünne…', %w[i iCs]], [' ', []], ['one more time', %w[strike]], [' ', []], ['I must', %w[b bCs]]
    ])
    expect(lines.size).to eq(3)
    expect(lines.last.at_xpath('r/rPr/b')).not_to be_nil
  end

  it 'sets apostrophes as Pandoc does for the song book' do
    expect(text(stanza("D'Sunn").first)).to eq('D’Sunn')
  end

  it "takes every chord letter's colour from the song book's own stylesheet" do
    expect(described_class.chord_colours.keys).to eq(%w[a b c d e f g])
    styles = Nokogiri::XML(described_class.styles_xml) { |config| config.strict }
    styles.remove_namespaces!
    fills = styles.xpath('//style[@type="character"]').to_h { |s| [s['styleId'], s.at_xpath('rPr/shd')['fill']] }
    expect(fills).to eq(described_class.chord_colours.to_h { |l, hex| ["Akkord#{l.upcase}", hex] }
                                                     .merge('AkkordX' => described_class::OTHER))
  end

  it 'writes a .docx: every part well-formed, no folder entries, the content types first' do
    song = File.expand_path('../fixtures/songs/riptide_-_vance_joy.md', __dir__)
    described_class.parts([song]).each_value { |xml| Nokogiri::XML(xml) { |config| config.strict } }

    Dir.mktmpdir do |dir|
      path = File.join(dir, 'Lieder zum Üben.docx')
      described_class.write!(path, [song])
      names, status = Open3.capture2('unzip', '-Z1', path)
      expect(status).to be_success
      expect(names.split("\n")).to eq(described_class::PARTS)

      document, = Open3.capture2('unzip', '-p', path, 'word/document.xml')
      expect(document).to include('Riptide')
    end
  end
end
