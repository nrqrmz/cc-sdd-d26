require "test_helper"

class KanbanBroadcasterTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @stream = KanbanBroadcaster::STREAM
  end

  test "assigned -> en_route emits 4 streams (remove + prepend + 2 column counts)" do
    order = create_order_with_status(:en_route)

    assert_broadcasts(@stream, 4) do
      KanbanBroadcaster.new(order, "assigned").call
    end
  end

  test "en_route -> delivered emits 5 streams (above + active_count)" do
    order = create_order_with_status(:delivered)

    assert_broadcasts(@stream, 5) do
      KanbanBroadcaster.new(order, "en_route").call
    end
  end

  test "remove broadcast targets the order's dom_id" do
    order = create_order_with_status(:en_route)

    payloads = capture_broadcasts(@stream) do
      KanbanBroadcaster.new(order, "assigned").call
    end

    remove = payloads.find { |p| p["data"].to_s.include?(%(action="remove")) } ||
             payloads.find { |p| p.to_s.include?(%(action="remove")) }
    assert remove, "expected a remove turbo-stream broadcast"
    assert_match(/target="order_#{order.id}"/, remove.to_s)
  end

  test "prepend broadcast targets the destination column" do
    order = create_order_with_status(:en_route)

    payloads = capture_broadcasts(@stream) do
      KanbanBroadcaster.new(order, "assigned").call
    end

    prepend = payloads.find { |p| p.to_s.include?(%(action="prepend")) }
    assert prepend, "expected a prepend turbo-stream broadcast"
    assert_match(/target="orders_en_route"/, prepend.to_s)
  end

  private

  def create_order_with_status(status)
    suffix = SecureRandom.hex(4)
    rider = User.create!(email: "rider_#{suffix}@example.com", password: "password123", role: :rider)
    product = Product.create!(name: "Margarita-#{suffix}", price: 150)
    order = Order.new(
      recipient_name: "Ana Gómez",
      recipient_phone: "5512345678",
      address: "Colima 143, CDMX",
      rider: rider,
      status: status
    )
    order.order_items.build(product: product, quantity: 1)
    order.save!
    order
  end
end
