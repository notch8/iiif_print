# Rails app template for the Hyrax 5 engine_cart app (see Gemfile.hyrax5).
# Hyrax 5 requires files from its app/ dirs, which Rails 7.1+ no longer puts on $LOAD_PATH.
inject_into_file 'config/application.rb', after: /config\.load_defaults.*\n/ do
  "    config.add_autoload_paths_to_load_path = true\n"
end

# Hyrax 5's engine loads Freyja, which requires pg even when the app uses SQLite.
gem 'pg'

# spec/support/iiif_print_models.rb defines an ActiveFedora FileSet; shadow Hyrax 5's Valkyrie one.
create_file 'app/models/file_set.rb', <<~RUBY
  class FileSet < ActiveFedora::Base
    include ::Hyrax::FileSetBehavior
  end
RUBY

# Indexing resolves thumbnail asset paths; don't compile the app's stylesheets to check them.
environment 'config.assets.check_precompiled_asset = false', env: 'test'
