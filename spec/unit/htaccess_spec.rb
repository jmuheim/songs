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

  # Tried on lied.li before it went in: without RewriteBase the rewrite
  # answered 404, and nginx passes a .br through as it is
  it "serves a browser that takes Brotli the .br the build wrote, where there is one, for .html, .css and .js alone" do
    expect(rules).to match(/RewriteEngine On\s+RewriteBase \/\s/)
    expect(rules).to match(
      /RewriteCond %\{HTTP:Accept-Encoding\} \\bbr\\b\s+RewriteCond %\{REQUEST_FILENAME\}\.br -f\s+RewriteRule \^\(\.\+\\\.\(\?:html\|css\|js\)\)\$ \$1\.br \[L\]/
    )
  end

  it "serves a .br as what it stands for, encoded, uncached like it, and never gzipped again" do
    { 'html' => 'text/html;charset=UTF-8', 'css' => 'text/css', 'js' => 'application/javascript' }.each do |ext, type|
      expect(rules).to match(/<FilesMatch "\\\.#{ext}\\\.br\$">\s+ForceType #{Regexp.escape(type)}\s+<\/FilesMatch>/)
    end
    expect(rules).to match(/<FilesMatch "\\\.br\$">\s+SetEnv no-gzip 1\s+<\/FilesMatch>/)
    expect(rules).to match(/<FilesMatch "\\\.br\$">\s+Header set Content-Encoding br\s+Header merge Vary Accept-Encoding\s+<\/FilesMatch>/)
    expect(rules).to match(/<FilesMatch "\\\.\(html\|css\|js\)\(\\\.br\)\?\$">\s+Header set Cache-Control "no-cache, must-revalidate"/)
  end
end
