# frozen_string_literal: true

namespace :sts_resources do
  ##
  # Usage:
  #
  # Create a Secure Token Exchange Resource object (until we have built a workflow into the
  # partner portal)
  #
  # Add necessary details about the resource to config/sts_resources.yml
  # Then run:
  # bundle exec rake sts_resources:upsert

  desc 'Create or update STS resources from sts_resources.yml'
  task upsert: :environment do
    resources = YAML.load_file(Rails.root.join('config/sts_resources.yml'))

    resources.each_value do |attrs|
      service_provider = ServiceProvider.find_by(issuer: attrs.fetch('issuer'))
      if service_provider.blank?
        warn "Missing ServiceProvider with issuer #{attrs.fetch('issuer').inspect}"
        exit(-1)
      end

      resource = StsResource.find_or_initialize_by(uri: attrs.fetch('uri'))
      resource.assign_attributes(
        consent_image_uri: attrs.fetch('consent_image_uri'),
        consent_text: attrs.fetch('consent_text'),
        initiate_login_uri: attrs.fetch('initiate_login_uri'),
        issuer: service_provider.issuer,
        learn_link: attrs.fetch('learn_link'),
        min_ial: attrs.fetch('min_ial'),
      )
      resource.save!

      puts "Upserted StsResource #{resource.uri} for #{resource.issuer}"
    end
  end
end
