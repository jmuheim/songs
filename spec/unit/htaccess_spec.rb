# The .htaccess is deployed verbatim and read by two hosts through a symlink
# (lied.li is the song book, songs.josh.ch its old address). Apache is not part
# of the run, so this pins the rule's text.
RSpec.describe '.htaccess' do
  let(:rules) do
    File.readlines(File.expand_path('../../.htaccess', __dir__)).reject { |line| line.start_with?('#') }.join
  end

  it "redirects songs.josh.ch and www.lied.li to lied.li, keeping the path" do
    expect(rules).to match(
      /RewriteCond %\{HTTP_HOST\} \^\(songs\\\.josh\\\.ch\|www\\\.lied\\\.li\)\$ \[NC\]\s+RewriteRule \^ https:\/\/lied\.li%\{REQUEST_URI\} \[R=301,L\]/
    )
  end

  it "has no condition that matches lied.li itself" do
    hosts = rules.scan(/RewriteCond %\{HTTP_HOST\} (\S+)/).flatten
    expect(hosts).to eq(['^(songs\.josh\.ch|www\.lied\.li)$'])
  end
end
