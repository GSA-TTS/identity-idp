require 'rails_helper'

RSpec.describe Users::ActingForController do
  let(:user) { create(:user, :proofed) }
  let(:service) { register_representative_service(friendly_name: 'Benefits') }
  let(:person) { create(:user, :proofed) }
  let(:request_url) { 'http://test.host/openid_connect/authorize?state=abc' }

  before do
    create(:service_provider_identity, user: person, service_provider_record: service)
    stub_sign_in(user)
    controller.session[:sp] = { issuer: service.issuer, request_url: }
  end

  def create_grant(**attributes)
    create(
      :representative_grant,
      :approved,
      representative: user,
      person:,
      issuer: service.issuer,
      **attributes,
    )
  end

  describe '#new' do
    render_views

    it 'lists the people the user can act for at this service, by name' do
      grant = create_grant(person_name: 'Jordan <b>Rivera</b>')
      other_service = register_representative_service
      create(:service_provider_identity, user: person, service_provider_record: other_service)
      create_grant(issuer: other_service.issuer)
      create_grant(ended_at: Time.zone.now)
      create_grant(approved_at: nil)
      create_grant(representative: create(:user))
      get :new

      expect(assigns(:grants)).to eq([grant])
      expect(response.body).to include('Jordan &lt;b&gt;Rivera&lt;/b&gt;')
      expect(response.body).to include(t('acting_for.intro', service: 'Benefits'))
    end

    it 'goes on with the sign-in when there is nobody to act for' do
      get :new

      expect(response).to redirect_to(request_url)
    end

    it 'goes to the account without a sign-in to a service' do
      create_grant
      controller.session.delete(:sp)
      get :new

      expect(response).to redirect_to(account_url)
    end
  end

  describe '#create' do
    it 'keeps the choice for this sign-in, and goes on with it' do
      grant = create_grant
      post :create, params: { acting_for: grant.uuid }

      expect(controller.session[:sp][:acting_for]).to eq(grant.uuid)
      expect(response).to redirect_to(request_url)
    end
  end
end
