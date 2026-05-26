class KanbanBroadcaster
  STREAM = "manager_kanban"

  def initialize(order, previous_status)
    @order = order
    @previous_status = previous_status
  end

  def call
    remove_card
    insert_card
    refresh_column_count(@previous_status)
    refresh_column_count(@order.status)
    refresh_active_count if @order.status == "delivered"
  end

  private

  def remove_card
    Turbo::StreamsChannel.broadcast_remove_to(
      STREAM, target: ActionView::RecordIdentifier.dom_id(@order)
    )
  end

  def insert_card
    Turbo::StreamsChannel.broadcast_prepend_to(
      STREAM,
      target: "orders_#{@order.status}",
      partial: "manager/orders/card",
      locals: { order: @order }
    )
  end

  def refresh_column_count(status)
    Turbo::StreamsChannel.broadcast_replace_to(
      STREAM,
      target: "count_#{status}",
      partial: "manager/orders/column_count",
      locals: { status: status, count: Order.where(status: status).count }
    )
  end

  def refresh_active_count
    Turbo::StreamsChannel.broadcast_replace_to(
      STREAM,
      target: "active_count",
      partial: "manager/orders/active_count",
      locals: { count: Order.where.not(status: :delivered).count }
    )
  end
end
