require 'fileutils'
require 'open3'
require 'strscan'
require 'tmpdir'
require_relative 'build_helpers'

# Writes songs into a Word file to print and practise from (./word): one song
# to a page, its chords inline as in the song book, shaded in the pills'
# colours. The .docx is written here, part by part, and zipped with `zip`:
# no Word library to install, and nothing but the song text to get right.
module WordExport
  module_function

  # The slide of tags and links, and the alternate fingerings: screen-only,
  # like in print.html.
  SKIPPED = [BuildHelpers::ABOUT_HEADING, BuildHelpers::NOTES_HEADING].freeze
  LINK    = /\[([^\]]*)\]\([^)]*\)/
  FONT    = 'Calibri'
  PAD     = " " # either side of a chord, so its shading reads as a pill
  OTHER   = 'D9D9D9' # a chord whose letter has no colour in the song book

  # The pills' colours, as the song book has them, by their letter.
  def chord_colours
    File.read(File.join(BuildHelpers::STYLE_DIR, 'shared.css'), encoding: 'UTF-8')
        .scan(/code\.([a-g]) \{ background-color: #(\h{6}); \}/)
        .to_h { |letter, hex| [letter, hex.upcase] }
  end

  def write!(path, song_files)
    Dir.mktmpdir do |dir|
      parts(song_files).each do |name, xml|
        FileUtils.mkdir_p(File.join(dir, File.dirname(name)))
        File.write(File.join(dir, name), xml)
      end
      # -D: no folder entries, which Word has refused to open; -nw: the
      # brackets in [Content_Types].xml are no wildcard
      out, status = Open3.capture2e('zip', '-X', '-D', '-q', '-nw', 'out.docx', *PARTS, chdir: dir)
      raise "zip failed: #{out}" unless status.success?

      FileUtils.mv(File.join(dir, 'out.docx'), path)
    end
  end

  PARTS = %w[[Content_Types].xml _rels/.rels docProps/core.xml docProps/app.xml
             word/document.xml word/styles.xml word/settings.xml word/footer1.xml
             word/_rels/document.xml.rels].freeze

  def parts(song_files)
    songs = song_files.map { |path| File.read(path, encoding: 'UTF-8') }
    {
      '[Content_Types].xml' => CONTENT_TYPES,
      '_rels/.rels' => ROOT_RELS,
      'docProps/core.xml' => CORE,
      'docProps/app.xml' => APP,
      'word/document.xml' => document_xml(songs),
      'word/styles.xml' => styles_xml,
      'word/settings.xml' => SETTINGS,
      'word/footer1.xml' => FOOTER,
      'word/_rels/document.xml.rels' => DOC_RELS
    }
  end

  def document_xml(songs)
    body = songs.each_with_index.flat_map { |content, i| song(content, first: i.zero?) }
    section = '<w:sectPr><w:footerReference w:type="default" r:id="rId3"/>' \
              '<w:pgSz w:w="11906" w:h="16838"/>' \
              '<w:pgMar w:top="1134" w:right="1247" w:bottom="1134" w:left="1247" ' \
              'w:header="567" w:footer="567" w:gutter="0"/></w:sectPr>'
    "#{XML}<w:document #{NS}><w:body>#{body.join}#{section}</w:body></w:document>"
  end

  # The paragraphs of one song: its title (and artist), then each section's
  # heading and stanzas. Every song but the first starts on a page of its own.
  def song(content, first:)
    title_lines, sections = BuildHelpers.song_sections(content)
    h1 = title_lines.find { |l| l.start_with?('# ') }.delete_prefix('# ').strip
    title, artist = BuildHelpers.title_and_artist(h1)

    out = [paragraph([run(title)], style: 'Heading1', page_break: !first,
                                   after: (240 unless artist), rule: !artist)]
    out << paragraph([run(artist)], style: 'Interpret', rule: true) if artist
    sections.reject { |s| SKIPPED.include?(s[:name]) }.each do |section|
      out << paragraph([run(section[:name])], style: 'Heading2')
      stanzas(section[:lines].drop(1)).each_with_index do |stanza, i|
        out.concat(stanza_paragraphs(stanza, gap: !i.zero?))
      end
    end
    out
  end

  def stanzas(lines)
    lines.join.strip.split(/\n\s*\n/).map { |s| s.lines.map(&:rstrip).join("\n") }
  end

  # A paragraph per line, each kept with the next, so that no stanza is split
  # across two pages. Bold, italic and strikethrough may span lines.
  def stanza_paragraphs(stanza, gap:)
    lines = [[]]
    format = { bold: false, italic: false, strike: false }
    s = StringScanner.new(stanza)
    until s.eos?
      if s.scan(LINK) then lines.last << run(s[1], **format)
      elsif s.scan(BuildHelpers::CHORD_REGEX) then lines.last << chord(s[1])
      elsif s.scan(/\*\*/) then format[:bold] = !format[:bold]
      elsif s.scan(/~~/) then format[:strike] = !format[:strike]
      elsif s.scan(/_/) then format[:italic] = !format[:italic]
      elsif s.scan(/\n/) then lines << []
      else lines.last << run(s.scan(/[^\[*~_\n]+|./), **format)
      end
    end
    lines.each_with_index.map do |runs, i|
      paragraph(runs, keep_next: i < lines.size - 1, before: (160 if gap && i.zero?))
    end
  end

  def run(text, bold: false, italic: false, strike: false)
    props = [('<w:b/><w:bCs/>' if bold), ('<w:i/><w:iCs/>' if italic), ('<w:strike/>' if strike)].join
    props = "<w:rPr>#{props}</w:rPr>" unless props.empty?
    "<w:r>#{props}<w:t xml:space=\"preserve\">#{escape(typography(text))}</w:t></w:r>"
  end

  # Chord styles are named by letter (Akkord C), so a colour changed in Word
  # changes every chord of that letter.
  def chord(name)
    letter = name[0].downcase
    style = chord_colours.key?(letter) ? letter.upcase : 'X'
    "<w:r><w:rPr><w:rStyle w:val=\"Akkord#{style}\"/></w:rPr>" \
      "<w:t xml:space=\"preserve\">#{escape(PAD + name + PAD)}</w:t></w:r>"
  end

  def paragraph(runs, style: nil, keep_next: false, page_break: false, before: nil, after: nil, rule: false)
    props = [
      ("<w:pStyle w:val=\"#{style}\"/>" if style),
      ('<w:keepNext/>' if keep_next),
      ('<w:pageBreakBefore/>' if page_break),
      ('<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="6" w:color="BFBFBF"/></w:pBdr>' if rule),
      ("<w:spacing#{" w:before=\"#{before}\"" if before}#{" w:after=\"#{after}\"" if after}/>" if before || after)
    ].join
    "<w:p>#{"<w:pPr>#{props}</w:pPr>" unless props.empty?}#{runs.join}</w:p>"
  end

  # As Pandoc makes them for the song book.
  def typography(text)
    text.gsub("'", '’').gsub('...', '…')
  end

  def escape(text)
    text.encode(xml: :text)
  end

  def styles_xml
    font = "<w:rFonts w:ascii=\"#{FONT}\" w:hAnsi=\"#{FONT}\" w:eastAsia=\"#{FONT}\" w:cs=\"#{FONT}\"/>"
    chords = chord_colours.map { |letter, fill| [letter.upcase, letter.upcase, fill] } + [['X', 'Sonstige', OTHER]]
    chord_styles = chords.map do |id, name, fill|
      "<w:style w:type=\"character\" w:customStyle=\"1\" w:styleId=\"Akkord#{id}\">" \
        "<w:name w:val=\"Akkord #{name}\"/><w:qFormat/>" \
        '<w:rPr><w:b/><w:bCs/><w:color w:val="000000"/>' \
        "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"#{fill}\"/></w:rPr></w:style>"
    end
    "#{XML}<w:styles #{NS}>" \
      "<w:docDefaults><w:rPrDefault><w:rPr>#{font}<w:noProof/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/>" \
      '<w:lang w:val="de-CH" w:eastAsia="de-CH" w:bidi="ar-SA"/></w:rPr></w:rPrDefault>' \
      '<w:pPrDefault><w:pPr><w:spacing w:after="0" w:line="288" w:lineRule="auto"/></w:pPr></w:pPrDefault>' \
      '</w:docDefaults>' \
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>' \
      '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/>' \
      '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' \
      '<w:pPr><w:keepNext/><w:keepLines/><w:spacing w:before="0" w:after="40"/><w:outlineLvl w:val="0"/></w:pPr>' \
      "<w:rPr>#{font}<w:b/><w:bCs/><w:color w:val=\"1A1A1A\"/><w:sz w:val=\"40\"/><w:szCs w:val=\"40\"/></w:rPr></w:style>" \
      '<w:style w:type="paragraph" w:customStyle="1" w:styleId="Interpret"><w:name w:val="Interpret"/>' \
      '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' \
      '<w:pPr><w:keepNext/><w:spacing w:before="0" w:after="240"/></w:pPr>' \
      "<w:rPr>#{font}<w:color w:val=\"666666\"/><w:sz w:val=\"26\"/><w:szCs w:val=\"26\"/></w:rPr></w:style>" \
      '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/>' \
      '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>' \
      '<w:pPr><w:keepNext/><w:keepLines/><w:spacing w:before="280" w:after="60"/><w:outlineLvl w:val="1"/></w:pPr>' \
      "<w:rPr>#{font}<w:b/><w:bCs/><w:color w:val=\"595959\"/><w:sz w:val=\"22\"/><w:szCs w:val=\"22\"/></w:rPr></w:style>" \
      '<w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/>' \
      '<w:pPr><w:jc w:val="center"/></w:pPr>' \
      '<w:rPr><w:color w:val="808080"/><w:sz w:val="18"/><w:szCs w:val="18"/></w:rPr></w:style>' \
      "#{chord_styles.join}</w:styles>"
  end

  XML = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n).freeze
  NS  = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" ' \
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'.freeze
  OFFICE = 'http://schemas.openxmlformats.org/officeDocument/2006'.freeze
  PACKAGE = 'http://schemas.openxmlformats.org/package/2006'.freeze

  # The page number, centred at the foot of every page.
  FOOTER = "#{XML}<w:ftr #{NS}><w:p><w:pPr><w:pStyle w:val=\"Footer\"/></w:pPr>" \
           '<w:r><w:fldChar w:fldCharType="begin"/></w:r>' \
           '<w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>' \
           '<w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r>' \
           '<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p></w:ftr>'.freeze

  # No red squiggles under the Mundart.
  SETTINGS = "#{XML}<w:settings #{NS}><w:hideSpellingErrors/><w:hideGrammaticalErrors/>" \
             '<w:defaultTabStop w:val="708"/><w:characterSpacingControl w:val="doNotCompress"/>' \
             '<w:compat><w:compatSetting w:name="compatibilityMode" ' \
             'w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat></w:settings>'.freeze

  CONTENT_TYPES = "#{XML}<Types xmlns=\"#{PACKAGE}/content-types\">" \
                  "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" \
                  '<Default Extension="xml" ContentType="application/xml"/>' \
                  '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' \
                  '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>' \
                  '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>' \
                  '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>' \
                  '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>' \
                  '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>' \
                  '</Types>'.freeze

  ROOT_RELS = "#{XML}<Relationships xmlns=\"#{PACKAGE}/relationships\">" \
              "<Relationship Id=\"rId1\" Type=\"#{OFFICE}/relationships/officeDocument\" Target=\"word/document.xml\"/>" \
              "<Relationship Id=\"rId2\" Type=\"#{PACKAGE}/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/>" \
              "<Relationship Id=\"rId3\" Type=\"#{OFFICE}/relationships/extended-properties\" Target=\"docProps/app.xml\"/>" \
              '</Relationships>'.freeze

  DOC_RELS = "#{XML}<Relationships xmlns=\"#{PACKAGE}/relationships\">" \
             "<Relationship Id=\"rId1\" Type=\"#{OFFICE}/relationships/styles\" Target=\"styles.xml\"/>" \
             "<Relationship Id=\"rId2\" Type=\"#{OFFICE}/relationships/settings\" Target=\"settings.xml\"/>" \
             "<Relationship Id=\"rId3\" Type=\"#{OFFICE}/relationships/footer\" Target=\"footer1.xml\"/>" \
             '</Relationships>'.freeze

  CORE = "#{XML}<cp:coreProperties xmlns:cp=\"#{PACKAGE}/metadata/core-properties\" " \
         'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:language>de-CH</dc:language></cp:coreProperties>'.freeze

  APP = "#{XML}<Properties xmlns=\"#{OFFICE}/extended-properties\">" \
        '<Application>Microsoft Office Word</Application></Properties>'.freeze
end
