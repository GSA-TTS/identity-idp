require 'rails_helper'

RSpec.describe 'app/assets/stylesheets/nds/_fonts.scss' do
  def ranges(list)
    list.split(',').map do |part|
      first, last = part.strip.delete_prefix('U+').split('-')
      first.hex..(last || first).hex
    end
  end

  let(:scss) { Rails.root.join('app/assets/stylesheets/nds/_fonts.scss').read }
  let(:latin_range) { ranges(scss[/\$inter-latin-range:([^;]+);/m, 1]) }

  it 'keeps every character of our content in the Latin Inter file' do
    # glyphs.txt is every character in our locale data (see lint_font_glyphs in the Makefile).
    # Inter has no Chinese characters, so those use the next font in any case.
    characters = Rails.root.join('app/assets/fonts/glyphs.txt').read.chomp.chars.uniq
      .reject { |char| char.match?(/\p{Han}|[\u3000-\u303F\uFF00-\uFFEF]/) }

    outside = characters.reject { |char| latin_range.any? { |range| range.cover?(char.ord) } }

    expect(outside).to be_empty
  end

  it 'gives the full Inter file only characters outside the Latin range' do
    full_face = scss.split('@font-face').find do |face|
      face.include?("'/inter/InterVariable.woff2'")
    end
    full_range = ranges(full_face[/unicode-range:([^;]+);/m, 1])

    overlap = full_range.flat_map(&:to_a) & latin_range.flat_map(&:to_a)

    expect(overlap).to be_empty
  end
end
