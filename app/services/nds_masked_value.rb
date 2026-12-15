# frozen_string_literal: true

# Refreshed-interface masking: bullets keep the full value's grouping and the
# last four digits, and screen readers hear "ending in 1234" instead.
module NDSMaskedValue
  MASK = '•'

  module_function

  def phone(phone)
    parsed = Phonelib.parse(phone)
    return if parsed.international.blank?
    prefix = "+#{parsed.country_code}"
    rest = parsed.international.delete_prefix(prefix)
    visible_from = rest.count('0-9') - 4
    seen = 0
    prefix + rest.gsub(/\d/) do |digit|
      seen += 1
      seen > visible_from ? digit : MASK
    end
  end

  def ssn(ssn)
    "#{MASK * 3}-#{MASK * 2}-#{last_four(ssn)}"
  end

  def phone_html(phone)
    masked = self.phone(phone)
    return if masked.blank?
    html(masked, I18n.t('nds.masked_value.phone_label', last_four: last_four(phone)))
  end

  def ssn_html(ssn)
    html(self.ssn(ssn), I18n.t('nds.masked_value.ssn_label', last_four: last_four(ssn)))
  end

  def hidden_html(value)
    html(value.to_s.tr('*', MASK), I18n.t('nds.masked_value.hidden_label'))
  end

  def last_four(value)
    value.to_s.gsub(/\D/, '').last(4)
  end

  def html(masked, label)
    helpers = ActionController::Base.helpers
    helpers.content_tag(:span, class: 'text-no-wrap') do
      helpers.content_tag(:span, masked, aria: { hidden: true }) +
        helpers.content_tag(:span, label, class: 'usa-sr-only')
    end
  end
end
