# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = '1.0'

# Add additional assets to the asset load path
Rails.application.config.assets.paths.push(
  'node_modules/intl-tel-input/build/img',
  'node_modules/intl-tel-input/build/css',
  'node_modules/@18f/identity-design-system/dist/assets/img',
  'node_modules/@18f/identity-design-system/dist/assets/fonts',
  'node_modules/@18f/identity-design-system/dist/assets/js',
)

# The NDS bundles reference the design system's mask icons as ../../img/nds-icons/..., relative to
# the design system's own CSS output; resolve them to the icons on the load path above (see
# lib/nds_design_system_image_urls.rb). It must run before Propshaft's CssAssetUrls.
require_relative '../../lib/nds_design_system_image_urls'
Rails.application.config.assets.compilers.unshift(['text/css', NdsDesignSystemImageUrls])
