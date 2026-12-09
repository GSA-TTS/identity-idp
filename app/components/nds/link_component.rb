# frozen_string_literal: true

module NDS
  # Net-new NDS link primitive (renders only in the nds layout). Renders an
  # anchor with the .link class; .link styles the external-link icon for
  # [target='_blank'] and supports the .link--nowrap modifier. new_tab: opens the
  # link in a new tab and tells screen readers so.
  class LinkComponent < BaseComponent
    attr_reader :url, :new_tab, :html_options

    def initialize(url:, new_tab: false, **html_options)
      @url = url
      @new_tab = new_tab
      @html_options = html_options
    end

    def call
      link_to(url, **link_options) do
        next content unless new_tab
        safe_join([content, tag.span(t('links.new_tab'), class: 'usa-sr-only')])
      end
    end

    private

    def link_options
      options = html_options.except(:class).merge(class: css_class)
      options[:target] = '_blank' if new_tab
      options
    end

    def css_class
      helpers.class_names('link', html_options[:class])
    end
  end
end
