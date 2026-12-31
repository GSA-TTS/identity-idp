require 'rails_helper'

RSpec.describe NDS::OptOutController do
  describe '#create' do
    let(:referer) { 'http://www.example.com/sign_up?source=agency' }
    let(:ui_experiment_uuid) { 'ui-experiment-uuid' }
    let(:ab_test_experiment) { AbTests::UI_REFRESH.experiment }
    let(:previous_bucket) { 'updated_ui' }

    before do
      request.env['HTTP_REFERER'] = referer
      cookies[:ui_experiment_uuid] = ui_experiment_uuid
      create(
        :ab_test_assignment,
        experiment: ab_test_experiment,
        discriminator: ui_experiment_uuid,
        bucket: previous_bucket,
      )
    end

    def persisted_bucket
      AbTestAssignment.bucket(experiment: ab_test_experiment, discriminator: ui_experiment_uuid)
    end

    it 'persists the opt-out to AbTestAssignment and redirects back' do
      post :create

      expect(persisted_bucket).to eq(:opt_out)
      expect(response).to redirect_to(referer)
    end

    it 'refreshes the cached nds_layout cookie to opt_out' do
      post :create

      set_cookie = controller.send(:cookies).instance_variable_get(:@set_cookies)
      expect(set_cookie['nds_layout'][:value]).to eq('opt_out')
      expect(set_cookie['nds_layout'][:httponly]).to eq(true)
    end

    it 'logs the opt-out event with the bucket that was previously persisted' do
      stub_analytics

      post :create

      expect(@analytics).to have_logged_event(
        :nds_look_and_feel_opted_out,
        previous_bucket: 'updated_ui',
      )
    end

    context 'when no AbTestAssignment row exists yet' do
      before { AbTestAssignment.destroy_all }

      it 'still persists the opt-out' do
        post :create

        expect(persisted_bucket).to eq(:opt_out)
      end

      it 'logs a nil previous bucket' do
        stub_analytics

        post :create

        expect(@analytics).to have_logged_event(
          :nds_look_and_feel_opted_out,
          previous_bucket: nil,
        )
      end
    end

    it 'clears the ui_test_bucket override cookie' do
      cookies[:ui_test_bucket] = 'nds'

      post :create

      expect(response.cookies).to include('ui_test_bucket' => nil)
    end

    it 'redirects to the root path when there is no referer' do
      request.env.delete('HTTP_REFERER')

      post :create

      expect(response).to redirect_to(root_path)
    end
  end
end
