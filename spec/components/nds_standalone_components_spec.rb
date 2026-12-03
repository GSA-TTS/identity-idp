require 'rails_helper'

# The NDS variants that legacy components delegate to in the NDS bucket are standalone, so no
# legacy sidecar stylesheet, script or icon leaks into NDS pages.
RSpec.describe 'NDS bucket variant components', type: :component do
  {
    NDSAlertComponent => [],
    NDSBadgeComponent => [],
    NDSButtonComponent => [],
    NDSModalComponent => ['modal_component'],
    NDSStepIndicatorComponent => [],
    NDS::ManageableAuthenticatorComponent => ['manageable_authenticator_component'],
  }.each do |component, scripts|
    describe component.name do
      it 'inherits from BaseComponent only' do
        expect(component.superclass).to eq(BaseComponent)
      end

      it 'loads no legacy stylesheet' do
        expect(component.stylesheets).to be_empty
      end

      it 'loads only the scripts it uses' do
        expect(component.scripts).to match_array(scripts)
      end
    end
  end

  context 'when the legacy component renders in the NDS bucket' do
    before do
      [AlertComponent, BadgeComponent, ButtonComponent, ModalComponent, StepIndicatorComponent]
        .each { |klass| allow_any_instance_of(klass).to receive(:nds_bucket?).and_return(true) }
    end

    it 'keeps the bucket switch for every delegating component' do
      expect(render_inline(AlertComponent.new(type: :success).with_content('x')))
        .to have_css('.usa-alert.usa-alert--success')
      expect(render_inline(BadgeComponent.new(variant: :success).with_content('x')))
        .to have_css('span.badge.badge--success')
      expect(render_inline(ButtonComponent.new(variant: :secondary).with_content('x')))
        .to have_css('button.usa-button.usa-button--secondary')
      expect(render_inline(ModalComponent.new { 'x' }))
        .to have_css('lg-modal > dialog.modal', visible: :all)
      expect(
        render_inline(
          StepIndicatorComponent.new(
            steps: [{ name: :one, title: 'One' }, { name: :two, title: 'Two' }],
            current_step: :two,
          ),
        ),
      ).to have_css('div.progress .progress__step[aria-current="step"]', text: 'Two')
    end
  end
end
