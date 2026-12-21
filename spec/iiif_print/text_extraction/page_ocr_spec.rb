require 'json'
require 'nokogiri'
require 'spec_helper'

RSpec.describe IiifPrint::TextExtraction::PageOCR do
  let(:fixture_path) do
    File.join(
      IiifPrint::GEM_PATH, 'spec', 'fixtures', 'files'
    )
  end

  let(:altoxsd) do
    xsdpath = File.join(fixture_path, 'alto-2-0.xsd')
    Nokogiri::XML::Schema(File.read(xsdpath))
  end

  # sample "snippet" images for OCR testing:
  let(:example_gray_tiff) { File.join(fixture_path, 'ocr_gray.tiff') }
  let(:example_mono_tiff) { File.join(fixture_path, 'ocr_mono.tiff') }
  let(:example_color_tiff) { File.join(fixture_path, 'ocr_color.tiff') }
  let(:example_gray_jp2) { File.join(fixture_path, 'ocr_gray.jp2') }
  let(:example_mono_jp2) { File.join(fixture_path, 'ocr_mono.jp2') }
  let(:ocr_from_gray_tiff) { described_class.new(example_gray_tiff) }

  describe "performs OCR" do
    def match_ocr_expectations(words)
      expect(words).to be_an(Array)
      expect(words).not_to be_empty
      expect(words[0]).to be_a(Hash)
      [:word, :coordinates].each do |key|
        expect(words[0].keys).to include key
      end
    end

    it "gets words and coordinates from grayscale source" do
      match_ocr_expectations(ocr_from_gray_tiff.words)
    end

    it "gets words and coordinates from one-bit source" do
      ocr = described_class.new(example_mono_tiff)
      match_ocr_expectations(ocr.words)
    end

    it "gets words and coordinates from color source" do
      ocr = described_class.new(example_color_tiff)
      match_ocr_expectations(ocr.words)
    end

    it "gets words and coordinates from jp2 source" do
      ocr = described_class.new(example_gray_jp2)
      match_ocr_expectations(ocr.words)
    end

    it "gets words and coordinates from one-bit jp2 source" do
      ocr = described_class.new(example_mono_jp2)
      match_ocr_expectations(ocr.words)
    end
  end

  describe "with configured preprocessing" do
    around do |example|
      IiifPrint.config.ocr_preprocess_options = '-colorspace gray -blur 0x1.5'
      example.run
    ensure
      IiifPrint.config.ocr_preprocess_options = nil
    end

    it "reads words from the image those options make" do
      ocr = described_class.new(example_gray_tiff)
      read_color = nil
      allow(ocr).to receive(:run_ocr).and_wrap_original do |original|
        read_color = IiifPrint::ImageTool.new(ocr.path).metadata[:color]
        original.call
      end
      expect(ocr.words).not_to be_empty
      expect(read_color).to eq 'gray'
    end
  end

  describe "scratch files" do
    include_context 'with recorded scratch dirs'

    it "deletes the JP2 intermediate, the preprocessed image and the hOCR once the words are read" do
      ocr = described_class.new(example_gray_jp2)
      expect(ocr.words).not_to be_empty
      expect(scratch_dirs.size).to eq 2
      expect(scratch_dirs).to all(satisfy { |dir| !Dir.exist?(dir) })
      expect(ocr.path).to eq example_gray_jp2
    end

    it "deletes them when reading the hOCR fails" do
      ocr = described_class.new(example_gray_tiff)
      allow(IiifPrint::TextExtraction::HOCRReader).to receive(:new).and_raise(RuntimeError, 'unreadable')
      expect { ocr.words }.to raise_error(RuntimeError, 'unreadable')
      expect(scratch_dirs.size).to eq 1
      expect(scratch_dirs).to all(satisfy { |dir| !Dir.exist?(dir) })
      expect(ocr.path).to eq example_gray_tiff
    end

    it "keeps a source that is itself in a Dir.mktmpdir" do
      source_dir = Dir.mktmpdir
      source = File.join(source_dir, 'ocr_mono.tiff')
      FileUtils.cp(example_mono_tiff, source)
      ocr = described_class.new(source)
      expect(ocr.words).not_to be_empty
      expect(File.exist?(source)).to be true
      expect(scratch_dirs - [source_dir]).to all(satisfy { |dir| !Dir.exist?(dir) })
    ensure
      FileUtils.rm_rf(source_dir)
    end

    it "keeps the preprocessed image's dimensions for width, height and word_json" do
      ocr = described_class.new(example_gray_tiff)
      tool_paths = []
      allow(IiifPrint::ImageTool).to receive(:new).and_wrap_original do |original, path|
        tool_paths << path
        original.call(path)
      end
      ocr.words
      expect(tool_paths.last).not_to eq example_gray_tiff
      expect { [ocr.width, ocr.height, ocr.word_json] }.not_to change(tool_paths, :size)
      expect([ocr.width, ocr.height]).to eq [418, 1046]
      expect(JSON.parse(ocr.word_json)['coords']).not_to be_empty
    end
  end

  describe "with libvips preprocessing" do
    around do |example|
      IiifPrint.config.ocr_preprocess_vips_blur_sigma = 1
      example.run
    ensure
      IiifPrint.config.ocr_preprocess_vips_blur_sigma = nil
    end

    it "reads words from the image libvips makes" do
      ocr = described_class.new(example_gray_jp2)
      allow(Open3).to receive(:capture2e).and_call_original
      ocr_inputs = []
      allow(ocr).to receive(:run_ocr).and_wrap_original do |original, dir|
        ocr_inputs << ocr.path
        original.call(dir)
      end
      words = ocr.words
      expect(Open3).to have_received(:capture2e).with('vips', 'gaussblur', kind_of(String), ocr_inputs.first, '1')
      expect(words).not_to be_empty
    end

    it "falls back to ImageMagick when libvips fails" do
      ocr = described_class.new(example_gray_tiff)
      allow(Open3).to receive(:capture2e).and_return(['vips: error', instance_double(Process::Status, success?: false, to_s: 'exit 1')])
      colors = []
      allow(ocr).to receive(:run_ocr).and_wrap_original do |original, dir|
        colors << IiifPrint::ImageTool.new(ocr.path).metadata[:color]
        original.call(dir)
      end
      expect(ocr.words).not_to be_empty
      expect(colors).to eq ['monochrome']
    end
  end

  describe "turns image into ALTO" do
    xit "takes grayscale tiff, outputs valid ALTO, geometry" do
      alto = ocr_from_gray_tiff.alto
      document = Nokogiri::XML(alto)
      errors = altoxsd.validate(document)
      expect(errors.length).to eq 0
      expect(document.at_css('PrintSpace')['WIDTH']).to eq "418"
      expect(document.at_css('PrintSpace')['HEIGHT']).to eq "1046"
    end
  end

  describe "plain text" do
    it "makes plain text available for image" do
      plain = ocr_from_gray_tiff.plain
      expect(plain.class).to be String
      expect(plain.length).to be > 0
    end
  end

  describe "JSON word coordinates" do
    it "passes properly formatted data to WordCoordsBuilder and receives output" do
      parsed = JSON.parse(ocr_from_gray_tiff.word_json)
      expect(parsed['coords'].length).to be > 1
      word = ocr_from_gray_tiff.words[0]
      word1 = parsed['coords'][word[:word]]
      word1_coords = word1[0]
      expect(word1_coords[2]).to eq word[:coordinates][2]
      expect(word1_coords[3]).to eq word[:coordinates][3]
    end
  end
end
