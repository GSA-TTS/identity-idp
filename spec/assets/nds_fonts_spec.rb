require 'rails_helper'

RSpec.describe 'Inter in nds_application.css', type: :request do
  # @return [Array<Range>] such as U+131, U+2000-206F or U+?? in the built CSS
  def ranges(list)
    list.split(',').map do |part|
      first, last = part.strip.delete_prefix('U+').split('-')
      first.tr('?', '0').hex..(last || first.tr('?', 'F')).hex
    end
  end

  def covers?(face, char)
    face[:ranges].any? { |range| range.cover?(char.ord) }
  end

  # The Inter faces that the browser gets, by file name
  let(:faces) do
    get root_path, params: { ui_test_bucket: 'nds' }
    get Nokogiri::HTML(response.body).at_css("link[href*='/nds_application-']")['href']
    font_faces = response.body.scan(/@font-face\s*\{([^}]*)\}/).flatten
    font_faces.grep(/font-family:\s*["']?Inter/).map do |face|
      {
        file: face[%r{/inter/([\w-]+)-\h+\.woff2}, 1],
        ranges: ranges(face[/unicode-range:([^;}]+)/, 1] || 'U+0-10FFFF'),
      }
    end
  end
  let(:latin_face) { faces.find { |face| face[:file] == 'InterVariable-latin' } }
  let(:full_face) { faces.find { |face| face[:file] == 'InterVariable' } }

  it 'keeps every character of our content in the Latin file' do
    # glyphs.txt is every character in our locale data (see lint_font_glyphs in the Makefile).
    # Inter has no Chinese characters, so those use the next font in any case.
    characters = Rails.root.join('app/assets/fonts/glyphs.txt').read.chomp.chars.uniq
      .reject { |char| char.match?(/\p{Han}|[\u3000-\u303F\uFF00-\uFFEF]/) }

    expect(characters.reject { |char| covers?(latin_face, char) }).to be_empty
  end

  it 'gives the full file only characters outside the Latin range' do
    overlap = full_face[:ranges].flat_map(&:to_a) & latin_face[:ranges].flat_map(&:to_a)

    expect(overlap).to be_empty
  end

  it 'has no face that the browser would download to look for Chinese characters' do
    expect(faces.pluck(:file)).to contain_exactly(
      'InterVariable-latin', 'InterVariable', 'InterVariable-Italic',
      'Inter-Regular', 'Inter-SemiBold', 'Inter-Bold'
    )
    expect(faces.select { |face| %w[中 文 。 ，].any? { |char| covers?(face, char) } }).to be_empty
  end
end
