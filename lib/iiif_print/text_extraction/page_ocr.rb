require 'json'
require 'open3'
require 'tmpdir'

# --
module IiifPrint
  # Module for text extraction (OCR or otherwise)
  module TextExtraction
    class PageOCR
      attr_accessor :html, :path

      def initialize(path, additional_tesseract_options: IiifPrint.config.additional_tesseract_options)
        @path = path
        # hOCR html:
        @html = nil
        @words = nil
        @source_meta = nil
        @box = nil
        @plain = nil
        @additional_tesseract_options = additional_tesseract_options
      end

      def run_ocr(dir = Dir.mktmpdir)
        outfile = File.join(dir, 'output_html')
        cmd = "OMP_THREAD_LIMIT=1 tesseract #{path} #{outfile}"
        cmd += " #{@additional_tesseract_options}" if @additional_tesseract_options.present?
        cmd += " hocr"
        `#{cmd}`
        outfile + '.hocr'
      end

      def load_words
        source = @path
        Dir.mktmpdir do |dir|
          preprocess_image(dir)
          reader = IiifPrint::TextExtraction::HOCRReader.new(run_ocr(dir))
          @words = reader.words
          @plain = reader.text
          # width and height must come from the image Tesseract read, which dir's removal deletes
          identify
        end
      ensure
        @path = source
      end

      def words
        load_words if @words.nil?
        @words
      end

      def word_json
        IiifPrint::TextExtraction::WordCoordsBuilder.json_coordinates_for(
          words: words,
          width: width,
          height: height
        )
      end

      def plain
        load_words if @plain.nil?
        @plain
      end

      def identify
        return @source_meta unless @source_meta.nil?
        @source_meta = IiifPrint::ImageTool.new(@path).metadata
      end

      def width
        identify[:width]
      end

      def height
        identify[:height]
      end

      def alto
        writer = IiifPrint::TextExtraction::RenderAlto.new(width, height)
        writer.to_alto(words)
      end

      private

      # transform the image into a one-bit TIFF for OCR; a one-bit JP2 is
      # converted too, since Leptonica cannot read JP2 at one bit per sample
      def preprocess_image(dir = Dir.mktmpdir)
        tool = IiifPrint::ImageTool.new(@path)
        return if tool.metadata[:color] == 'monochrome' && tool.metadata[:content_type] != 'image/jp2'
        intermediate_path = File.join(dir, 'monochrome-interim.tif')
        tool.convert(intermediate_path, true, options: IiifPrint.config.ocr_preprocess_options) unless vips_preprocess(tool, intermediate_path)
        @path = intermediate_path
      end

      def vips_preprocess(tool, destination)
        sigma = IiifPrint.config.ocr_preprocess_vips_blur_sigma
        return false if sigma.blank?
        tool.vips_gray_blur(destination, sigma)
        true
      rescue IiifPrint::ImageTool::CommandError, SystemCallError => e
        Rails.logger.warn("[PageOCR] libvips preprocessing failed, using ImageMagick: #{e.message}")
        false
      end
    end
  end
end
