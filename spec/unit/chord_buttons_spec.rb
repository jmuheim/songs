require 'nokogiri'
require_relative '../../lib/build_helpers'

RSpec.describe 'chord_buttons' do
  include BuildHelpers

  def parse(html)
    Nokogiri::HTML(chord_buttons(%(<div class="reveal"><div class="slides">#{html}</div></div>)))
  end

  it "wraps each chord's <code> in a real <button>, which keeps the code (its coloured pill) inside" do
    doc = parse('<section class="slide level2"><p>I was <code class="a">Am</code> scared of <code class="g">G7</code> dentists</p></section>')
    buttons = doc.css('section p > button')
    expect(buttons.map(&:to_html)).to eq([
      '<button type="button" class="chord" lang="en" aria-label="A minor"><code class="a">Am</code></button>',
      '<button type="button" class="chord" lang="en" aria-label="G seven"><code class="g">G7</code></button>'
    ])
    expect(doc.at_css('section p').text).to eq('I was Am scared of G7 dentists') # in place, nothing lost
  end

  it 'makes the percussive [X] a button too' do
    button = parse('<section><p><code class="x">X</code></p></section>').at_css('button.chord')
    expect(button.at_css('code.x')).not_to be_nil
    expect(button['aria-label']).to eq('percussive hit')
  end

  # A screen reader read „Am" out as „am", and „E" as „grosses E"
  it 'names every chord in English as it is spoken, the book\'s B a B, and leaves one it cannot read as written' do
    {
      'C' => 'C major', 'Am' => 'A minor', 'F#m' => 'F sharp minor', 'Bb' => 'B flat major', 'B7' => 'B seven',
      'Am/E' => 'A minor over E', 'D/F#' => 'D major over F sharp', 'E7/G#' => 'E seven over G sharp',
      'Cmaj7' => 'C major seven', 'FM7' => 'F major seven', 'Am7' => 'A minor seven', 'Dm6' => 'D minor six',
      'Gsus4' => 'G sus four', 'Dsus' => 'D sus four', 'Asus2' => 'A sus two', 'A7sus4' => 'A seven sus four',
      'Cadd9' => 'C add nine', 'Emadd9' => 'E minor add nine', 'G5' => 'G five', 'C2' => 'C two',
      'G#dim' => 'G sharp diminished', 'D+' => 'D augmented', 'Baug' => 'B augmented',
      'Hm' => 'Hm', 'G15' => 'G15', 'C/X' => 'C/X'
    }.each { |chord, spoken| expect(spoken_chord(chord)).to eq(spoken), chord }
  end

  it "leaves code that isn't a chord alone: a fingering legend's <pre><code>, and a class chords.js has no fingering for" do
    doc = parse('<section><pre><code>A |x 0 2 2 2 0|</code></pre><p><code class="n">N.C.</code></p></section>')
    expect(doc.at_css('button')).to be_nil
  end
end
