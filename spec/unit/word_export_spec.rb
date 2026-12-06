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

  # The text Word shows: a chord's name in its pill, not the fallback for
  # applications that draw no shapes
  def text(node)
    node.xpath('.//t[not(ancestor::Fallback)]').map(&:text).join
  end

  NARROW = "\u202f"

  # The chords' pills in order: their names, their widths and heights in pt
  def pills(node)
    node.xpath('.//inline').map do |inline|
      extent = inline.at_xpath('extent')
      [text(inline), extent['cx'].to_i / 12_700.0, extent['cy'].to_i / 12_700.0]
    end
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

  it 'sets the songs in two columns, running on, every one but the first set apart from the one before' do
    doc = document(song, song)
    expect(doc.at_xpath('//body/sectPr/cols')['num']).to eq('2')
    expect(doc.xpath('//pageBreakBefore')).to be_empty
    titles = doc.xpath("//p[pPr/pStyle/@val='Heading1']")
    expect(titles.map { |p| p.at_xpath('pPr/spacing')&.[]('before') }).to eq([nil, '360'])
  end

  it 'sets a chord as a pill: a rounded shape in the line, as wide as its name, the name in it in its style' do
    p = stanza('I was [Am] scared of [G7] den[C]tists').first
    expect(text(p)).to eq("I was #{NARROW}Am#{NARROW} scared of #{NARROW}G7#{NARROW} den#{NARROW}C#{NARROW}tists")
    # Arial Bold 9pt: A 722, m 889, 7 556, C 722 per 1000 em, and 3.5pt either side
    expect(pills(p).map { |name, width, height| [name, width.round(1), height] }).to eq(
      [['Am', 21.5, 10.5], ['G7', 19.0, 10.5], ['C', 13.5, 10.5]]
    )
    expect(p.xpath('.//wsp/spPr/prstGeom').map { |g| g['prst'] }).to eq(%w[roundRect] * 3)
    expect(p.xpath('.//wsp/spPr/prstGeom/avLst/gd').map { |g| g['fmla'] }).to eq(['val 22000'] * 3) # as rounded as the book's
    # The text box as Word writes it: with fewer settings, the name sank
    expect(p.xpath('.//wsp/bodyPr').map { |b| b.attributes.slice('wrap', 'anchor', 'lIns', 'tIns', 'compatLnSpc').transform_values(&:value) })
      .to eq([{ 'wrap' => 'square', 'anchor' => 'ctr', 'lIns' => '0', 'tIns' => '0', 'compatLnSpc' => '1' }] * 3)
    expect(p.xpath('.//wsp/spPr/solidFill/srgbClr').map { |c| c['val'] }).to eq(%w[808080] * 3)
    expect(p.xpath('.//txbxContent//r/rPr/rStyle').map { |s| s['val'] }).to eq(%w[Akkord] * 3)
    # Lowered onto the baseline, its paragraph mark at its own size, not the
    # words': else the name sank below the pill's middle
    expect(p.xpath('r[.//inline]/rPr/position').map { |pos| pos['val'] }).to eq(%w[-4] * 3)
    expect(p.xpath('.//txbxContent/p/pPr/rPr/sz').map { |sz| sz['val'] }).to eq(%w[18] * 3)
    # An application that draws no shapes shows the name
    expect(p.xpath('.//Fallback/t').map(&:text)).to eq(%w[Am G7 C])
  end

  it 'gives a pill at least as wide as high, and every shape an id of its own' do
    doc = document("# Lied\n\n## Strophe 1\n\n[I] and [Am]\n")
    expect(pills(doc).map { |name, width, _| [name, width.round(1)] }).to eq([['I', 10.5], ['Am', 21.5]])
    expect(doc.xpath('//docPr').map { |d| d['id'] }).to eq(%w[1 2])
  end

  it 'reads chords as the song book does: a link, or a word in lowercase, is no chord' do
    p = stanza('Sing [Lied](https://example.com) and [x] [Am]').first
    expect(text(p)).to eq("Sing Lied and [x] #{NARROW}Am#{NARROW}")
    expect(pills(p).map(&:first)).to eq(['Am'])
  end

  it 'keeps each line of a stanza with the next, not the whole song, and sets the stanzas apart' do
    lines = stanza("[C] one\n[G] two\n\n[Am] three\n[F] four")
    expect(lines.map { |p| !p.at_xpath('pPr/keepNext').nil? }).to eq([true, false, true, false])
    expect(lines.map { |p| p.at_xpath('pPr/spacing')&.[]('before') }).to eq([nil, nil, '120', nil])
  end

  it 'goes on indented where a line is too long for its column' do
    lines = stanza("[C] one\n[G] two")
    expect(lines.map { |p| p.at_xpath('pPr/ind').then { |ind| [ind['left'], ind['hanging']] } }).to eq([%w[284 284]] * 2)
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

  it 'sets the chords’ names white, in Arial Bold 9pt, for a black-and-white printer, and the words at 12pt' do
    styles = Nokogiri::XML(described_class.styles_xml) { |config| config.strict }
    styles.remove_namespaces!
    chords = styles.xpath('//style[@type="character"]')
    expect(chords.map { |s| s['styleId'] }).to eq(['Akkord'])
    expect(chords.first.at_xpath('rPr/color')['val']).to eq('FFFFFF')
    expect(chords.first.at_xpath('rPr/rFonts')['ascii']).to eq('Arial')
    expect(chords.first.at_xpath('rPr/sz')['val']).to eq('18') # 9pt
    expect(styles.at_xpath('//docDefaults/rPrDefault/rPr/sz')['val']).to eq('24') # 12pt
  end

  # Word skips an element out of the schema's order, and what comes after it:
  # the chords' names sank in their pills for it
  it "writes the paragraphs' and runs' properties in the schema's order" do
    ppr = %w[pStyle keepNext keepLines pageBreakBefore pBdr spacing ind jc outlineLvl rPr]
    rpr = %w[rStyle rFonts b bCs i iCs strike noProof color position sz szCs shd lang]
    styles = Nokogiri::XML(described_class.styles_xml) { |config| config.strict }
    styles.remove_namespaces!
    [document(song, "# Lied\n\n## Strophe 1\n\n**[Am] x** _y_ ~~z~~\n"), styles].each do |doc|
      { 'pPr' => ppr, 'rPr' => rpr }.each do |name, order|
        doc.xpath("//#{name}").each do |props|
          names = props.element_children.map(&:name)
          expect(names - order).to be_empty, "#{name}: #{names.join(' ')}"
          expect(names.sort_by { |n| order.index(n) }).to eq(names), "#{name}: #{names.join(' ')}"
        end
      end
    end
  end

  it 'writes a .docx: every part well-formed, no folder entries, the content types first' do
    song = File.expand_path('../fixtures/songs/riptide_-_vance_joy.md', __dir__)
    described_class.parts([song]).each_value { |xml| Nokogiri::XML(xml) { |config| config.strict } }

    Dir.mktmpdir do |dir|
      path = File.join(dir, 'Playlist.docx')
      described_class.write!(path, [song])
      names, status = Open3.capture2('unzip', '-Z1', path)
      expect(status).to be_success
      expect(names.split("\n")).to eq(described_class::PARTS)

      document, = Open3.capture2('unzip', '-p', path, 'word/document.xml')
      expect(document).to include('Riptide')
    end
  end
end
