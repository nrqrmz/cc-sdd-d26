require "test_helper"

class OrderTest < ActiveSupport::TestCase # rubocop:disable Metrics/ClassLength
  def valid_attrs
    { recipient_name: "Ana Gómez", recipient_phone: "5512345678", address: "Colima 143, CDMX" }
  end

  test "defaults to pending with no rider" do
    order = Order.new(valid_attrs)
    assert order.pending?
    assert_nil order.rider
  end

  test "requires recipient_name, recipient_phone, address" do
    order = Order.new
    assert_not order.valid?
    assert_includes order.errors[:recipient_name], "can't be blank"
    assert_includes order.errors[:recipient_phone], "can't be blank"
    assert_includes order.errors[:address], "can't be blank"
  end

  test "rider is optional" do
    order = Order.new(valid_attrs)
    order.valid?
    assert_empty order.errors[:rider]
  end

  test "total sums the subtotals of its items" do
    margarita = Product.create!(name: "Margarita", price: 150)
    soda = Product.create!(name: "Coca-Cola", price: 30)
    order = Order.new(valid_attrs)
    order.order_items.build(product: margarita, quantity: 2) # 300
    order.order_items.build(product: soda, quantity: 1)      # 30
    assert_equal 330, order.total
  end

  test "is invalid without at least one item" do
    order = Order.new(valid_attrs)
    assert_not order.valid?
    assert_includes order.errors[:base], "must have at least one item"
  end

  test "is valid with one item" do
    product = Product.create!(name: "Margarita", price: 150)
    order = Order.new(valid_attrs)
    order.order_items.build(product: product, quantity: 1)
    assert order.valid?
  end

  test "geocodes the address on save" do
    order = create_order
    assert_equal 19.4326, order.latitude
    assert_equal(-99.1332, order.longitude)
  end

  test "does not re-geocode when address is unchanged" do
    order = create_order
    order.latitude = 0.0
    order.longitude = 0.0
    order.update!(recipient_name: "Otra persona") # address unchanged
    assert_equal 0.0, order.latitude # geocode callback did not overwrite
  end

  test "assign_to! moves pending -> assigned and sets the rider" do
    rider = User.create!(email: "r@example.com", password: "password123", role: :rider)
    order = create_order
    assert order.assign_to!(rider)
    assert order.reload.assigned?
    assert_equal rider, order.rider
  end

  test "assign_to! is rejected when not pending" do
    rider = User.create!(email: "r2@example.com", password: "password123", role: :rider)
    order = create_order
    order.assign_to!(rider)
    assert_not order.assign_to!(rider) # already assigned
  end

  test "mark_en_route! requires assigned, mark_delivered! requires en_route" do
    rider = User.create!(email: "r3@example.com", password: "password123", role: :rider)
    order = create_order
    assert_not order.mark_en_route! # still pending
    order.assign_to!(rider)
    assert order.mark_en_route!
    assert order.reload.en_route?
    assert order.mark_delivered!
    assert order.reload.delivered?
  end

  test "mark_en_route! broadcasts 4 streams to manager_kanban" do
    include_action_cable_test_helper!
    rider = User.create!(email: "r_bcast@example.com", password: "password123", role: :rider)
    order = create_order
    order.assign_to!(rider)

    assert_broadcasts(KanbanBroadcaster::STREAM, 4) { order.mark_en_route! }
  end

  test "mark_delivered! broadcasts 5 streams to manager_kanban" do
    include_action_cable_test_helper!
    rider = User.create!(email: "r_bcast2@example.com", password: "password123", role: :rider)
    order = create_order
    order.assign_to!(rider)
    order.mark_en_route!

    assert_broadcasts(KanbanBroadcaster::STREAM, 5) { order.mark_delivered! }
  end

  test "assign_to! does not broadcast (status change is out of scope)" do
    include_action_cable_test_helper!
    rider = User.create!(email: "r_bcast3@example.com", password: "password123", role: :rider)
    order = create_order

    assert_broadcasts(KanbanBroadcaster::STREAM, 0) { order.assign_to!(rider) }
  end

  test "update without status change does not broadcast" do
    include_action_cable_test_helper!
    rider = User.create!(email: "r_bcast4@example.com", password: "password123", role: :rider)
    order = create_order
    order.assign_to!(rider)

    assert_broadcasts(KanbanBroadcaster::STREAM, 0) { order.update!(recipient_name: "Otra persona") }
  end

  private

  def create_order
    product = Product.create!(name: "Margarita", price: 150)
    order = Order.new(valid_attrs)
    order.order_items.build(product: product, quantity: 1)
    order.save!
    order
  end

  def include_action_cable_test_helper!
    return if self.class.include?(ActionCable::TestHelper)

    self.class.include ActionCable::TestHelper
  end
end
