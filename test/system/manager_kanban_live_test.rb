require "application_system_test_case"

class ManagerKanbanLiveTest < ApplicationSystemTestCase
  setup do
    OrderItem.delete_all
    Order.delete_all
    @manager = User.create!(email: "manager_live@example.com", password: "password123", role: :manager)
    @rider = User.create!(email: "rider_live@example.com", password: "password123", role: :rider)
    @product = Product.create!(name: "Margarita", price: 150)
  end

  test "card moves between columns when status transitions to en_route then delivered" do
    order = build_assigned_order

    login_as(@manager, scope: :user)
    visit manager_orders_path

    within "#orders_assigned" do
      assert_selector "##{dom_id(order)}"
    end

    # Trigger the rider-side transition directly on the model; the after_update_commit
    # fires the broadcast, which is delivered to the Capybara-driven browser via the test
    # cable adapter.
    order.mark_en_route!

    within "#orders_en_route" do
      assert_selector "##{dom_id(order)}", wait: 5
    end
    within "#orders_assigned" do
      assert_no_selector "##{dom_id(order)}"
    end

    order.mark_delivered!

    within "#orders_delivered" do
      assert_selector "##{dom_id(order)}", wait: 5
    end
    assert_selector "#active_count", text: "0 órdenes activas"
  end

  private

  def build_assigned_order
    order = Order.new(
      recipient_name: "Ana Gómez",
      recipient_phone: "5512345678",
      address: "Colima 143, CDMX",
      rider: @rider,
      status: :assigned
    )
    order.order_items.build(product: @product, quantity: 1)
    order.save!
    order
  end

  def dom_id(record)
    ActionView::RecordIdentifier.dom_id(record)
  end
end
