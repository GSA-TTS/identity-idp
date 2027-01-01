module TestAccountHelper
  PAYMENT_PLAN_IDENTITY = {
    'first_name' => 'Testy',
    'last_name' => 'Payer',
    'dob' => '1980-01-01',
    'address1' => '1 Test Way',
    'city' => 'Exampleton',
    'state' => 'UT',
    'zipcode' => '84000',
    'phone' => '801-555-0100',
    'ssn' => '123-00-4567',
  }.freeze

  ITIN_IDENTITY = PAYMENT_PLAN_IDENTITY.merge('ssn' => '900-00-4567').freeze

  def enable_test_accounts(issuers: [], identities: {})
    allow(IdentityConfig.store).to receive_messages(
      test_accounts_enabled: true,
      test_accounts_allowed_issuers: issuers,
      test_accounts_identities: {
        'payment_plan' => PAYMENT_PLAN_IDENTITY,
        'itin_payment_plan' => ITIN_IDENTITY,
      }.merge(identities),
    )
  end
end
