require 'spec_helper'

RSpec.describe IiifPrint::BaseDerivativeService do
  let(:file_set) { double(FileSet) }
  let(:service) { described_class.new(file_set) }
  let(:image_file) { double(image?: true) }
  let(:other_file) { double(image?: false) }

  describe '#valid?' do
    subject { service.valid? }

    context 'when given an image file' do
      let(:file_set) { double(FileSet, mime_type: 'image/tiff', class: FileSet, original_file: image_file) }

      it { is_expected.to be_truthy }
    end

    context 'when given a non-image file' do
      let(:file_set) { double(FileSet, mime_type: 'audio/mpeg', class: FileSet, original_file: other_file) }

      it { is_expected.to be_falsey }
    end
  end

  describe '#jp2_convert' do
    let(:jp2) { File.join(IiifPrint::GEM_PATH, 'spec', 'fixtures', 'files', 'ocr_gray.jp2') }
    let(:scratch_dirs) { [] }
    let(:converted_from) { [] }

    before do
      allow(Dir).to receive(:mktmpdir).and_wrap_original do |original, *args, &block|
        original.call(*args, &block).tap { |dir| scratch_dirs << dir }
      end
      allow(service).to receive(:im_convert) { converted_from << service.instance_variable_get(:@source_path) }
      service.instance_variable_set(:@source_path, jp2)
    end

    it "converts from the intermediate, then deletes it and restores the source" do
      service.jp2_convert
      expect(converted_from.first).to start_with(scratch_dirs.first)
      expect(Dir.exist?(scratch_dirs.first)).to be false
      expect(service.instance_variable_get(:@source_path)).to eq jp2
    end

    it "deletes the intermediate when the conversion fails" do
      allow(service).to receive(:im_convert).and_raise(RuntimeError, 'convert failed')
      expect { service.jp2_convert }.to raise_error(RuntimeError, 'convert failed')
      expect(Dir.exist?(scratch_dirs.first)).to be false
      expect(service.instance_variable_get(:@source_path)).to eq jp2
    end
  end

  describe "instance" do
    subject { service }

    it { is_expected.to respond_to :target_extension }
  end
end
