# frozen_string_literal: true

module LinkHelper
  def new_tab_link_to(name = nil, options = nil, html_options = nil, &block)
    html_options, options, name = options, name, capture(&block) if block

    html_options ||= {}
    # NDS: the DS marks new-tab links itself (`.link[target='_blank']`) and ships no
    # `usa-link--external` icon asset, so that class only leaves an empty gap there.
    nds = if html_options.key?(:nds_layout)
            html_options.delete(:nds_layout)
          else
            new_tab_link_nds_layout?
          end
    html_options[:target] = '_blank'
    html_options[:class] = [*html_options[:class], 'usa-link--external'] unless nds

    name = ERB::Util.unwrapped_html_escape(name).rstrip.html_safe # rubocop:disable Rails/OutputSafety
    name << content_tag('span', t('links.new_tab'), class: 'usa-sr-only')

    link_to(name, options, html_options)
  end

  def button_or_link_to(name = nil, options = nil, html_options = nil, &block)
    html_options, options, name = options, name, block if block
    html_options ||= {}
    method = html_options[:method] || :get
    helper_method = method == :get ? :link_to : :button_to
    html_options.delete(:method) if helper_method == :link_to
    send(helper_method, name, options, html_options, &block)
  end

  private

  # Inside a ViewComponent, nds_layout? lives on the view context: the component forwards it
  # through method_missing but not respond_to?, so `try(:nds_layout?)` would always be nil there.
  # Ask the component's helpers instead, and default to legacy when the bucket can't be resolved
  # (no view context helper, or no auth context in an isolated render), as NDSBucketResolvable does.
  def new_tab_link_nds_layout?
    return nds_layout? if respond_to?(:nds_layout?)
    return false unless respond_to?(:helpers) && helpers.respond_to?(:nds_layout?)

    helpers.nds_layout?
  rescue Devise::MissingWarden
    false
  end
end
