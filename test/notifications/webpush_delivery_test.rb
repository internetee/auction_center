require 'test_helper'

class WebpushDeliveryTest < ActiveSupport::TestCase
  ENDPOINT = 'https://push.example.test/subscription'.freeze

  def test_sends_an_encrypted_vapid_signed_push_to_the_subscriber
    user = users(:participant)
    user.webpush_subscription.update!(endpoint: ENDPOINT, p256dh: browser_public_key, auth: encode(SecureRandom.bytes(16)))
    push = stub_request(:post, ENDPOINT)
           .with(headers: { 'Content-Encoding' => 'aes128gcm', 'Authorization' => /\Avapid t=.+,k=.+/ })
           .to_return(status: 201)

    AuctionWinnerNotification.with(auction: auctions(:valid_with_offers)).deliver(user)

    assert_requested push
  end

  private

  def browser_public_key
    encode(OpenSSL::PKey::EC.generate('prime256v1').public_key.to_bn.to_s(2))
  end

  def encode(bytes)
    Base64.urlsafe_encode64(bytes)
  end
end
