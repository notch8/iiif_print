RSpec.shared_context 'with recorded scratch dirs' do
  let(:scratch_dirs) { [] }

  before do
    allow(Dir).to receive(:mktmpdir).and_wrap_original do |original, *args, &block|
      next original.call(*args).tap { |dir| scratch_dirs << dir } unless block
      original.call(*args) do |dir|
        scratch_dirs << dir
        block.call(dir)
      end
    end
  end
end
