# Manager kanban — live updates on rider transitions

**Date:** 2026-05-26
**Status:** Approved for planning

## Summary

The manager's order kanban (`/manager/orders`) updates in real time over Turbo Streams + Action Cable (Solid Cable) when a rider transitions an order to `en_route` or `delivered`. The card moves between columns, column counts adjust, and the "X órdenes activas" badge updates — without a page reload.

## Scope

**In scope:** live updates on `assigned → en_route` and `en_route → delivered` transitions, driven by `Order#mark_en_route!` and `Order#mark_delivered!`.

**Out of scope:**
- Order creation (a new pending order does not appear live; manager refreshes).
- Manager-driven assignment (`pending → assigned`); existing redirect flow remains.
- Order `show` page live updates.
- Rider-side views.
- Replay of missed broadcasts on Action Cable reconnect.

## Architecture

- **Event source:** an `after_update_commit` callback on `Order` fires when `saved_change_to_status?` and the new status is `en_route` or `delivered`.
- **Broadcast orchestrator:** a `KanbanBroadcaster` PORO (`app/broadcasters/kanban_broadcaster.rb`) emits four or five Turbo Streams per transition to a single channel: `"manager_kanban"`.
- **Subscriber:** `manager/orders/index.html.erb` adds `<%= turbo_stream_from "manager_kanban" %>`. Only managers reach this view (enforced by `Manager::BaseController#require_manager`), so the signed channel name is never rendered in rider/anonymous HTML.
- **Transport:** Action Cable over Solid Cable, already configured in `config/cable.yml` for the Rails 8 trifecta. No new infra.

## Streams per transition

For every qualifying transition the broadcaster sends, in order:

1. `turbo_stream.remove` targeting `dom_id(order)` — removes the card from its previous column. Idempotent.
2. `turbo_stream.prepend` to `orders_<new_status>`, rendering `manager/orders/_card.html.erb` — inserts the card at the top of the destination column.
3. `turbo_stream.replace` to `count_<previous_status>` — re-renders that column's count using `_column_count.html.erb`.
4. `turbo_stream.replace` to `count_<new_status>` — same partial, new column.
5. Only on `en_route → delivered`: `turbo_stream.replace` to `active_count` — re-renders `_active_count.html.erb` with `Order.where.not(status: :delivered).count`.

Counts are recomputed with `COUNT` queries on each broadcast (not incrementally). Three lightweight queries are acceptable given event rate and table size; incremental counters would drift if two transitions cross.

**Ordering inside the destination column:** `prepend` (most recent activity at top). The natural `created_at desc` order is intentionally not preserved across the move — the manager wants to see the latest activity first.

## Model changes

`app/models/order.rb`:

```ruby
after_update_commit :broadcast_kanban_transition

private

def broadcast_kanban_transition
  return unless saved_change_to_status?
  return unless %w[en_route delivered].include?(status)

  KanbanBroadcaster.new(self, saved_change_to_status.first).call
end
```

The guard ensures `update(rider: ...)` without a status change emits nothing, preserving the "assignment is out of scope" decision.

## Broadcaster

New file `app/broadcasters/kanban_broadcaster.rb`:

```ruby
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
```

We use the explicit `Turbo::StreamsChannel.broadcast_*_to` API (not the declarative `broadcasts_to` macro) because we compose four distinct actions per event.

`app/broadcasters/` is added to `config.autoload_paths` if Zeitwerk doesn't pick it up automatically (it should under default Rails 8 config).

## View changes

### `app/views/manager/orders/index.html.erb`

Add the Turbo subscription, stable ids, and route counts through the new partials:

```erb
<%= turbo_stream_from "manager_kanban" %>

<div class="board">
  <header class="board__top">
    <div>
      <h1 class="board__title">Tablero de órdenes</h1>
      <%= render "active_count", count: @active_count %>
    </div>
    <%= link_to new_manager_order_path, class: "btn btn-brand" do %>
      <i class="fa-solid fa-plus"></i> Nueva orden
    <% end %>
  </header>

  <div class="kanban">
    <% Order.statuses.each_key do |status| %>
      <% orders = @orders_by_status[status] || [] %>
      <section class="kanban-column kanban-column--<%= status %>">
        <div class="kanban-column__head">
          <span class="kanban-column__dot"></span>
          <span class="kanban-column__title"><%= Manager::OrdersController::STATUS_LABELS[status] %></span>
          <%= render "column_count", status: status, count: orders.size %>
        </div>
        <div id="orders_<%= status %>" class="kanban-column__list">
          <%= render partial: "card", collection: orders, as: :order %>
        </div>
      </section>
    <% end %>
  </div>
</div>
```

### New micro-partials

- `app/views/manager/orders/_active_count.html.erb`:
  ```erb
  <p id="active_count" class="board__sub"><%= count %> órdenes activas</p>
  ```
- `app/views/manager/orders/_column_count.html.erb`:
  ```erb
  <span id="count_<%= status %>" class="kanban-column__count"><%= count %></span>
  ```

### `app/views/manager/orders/_card.html.erb`

Wrap the existing `link_to` so `dom_id(order)` resolves to a root element:

```erb
<%= tag.div id: dom_id(order), class: "order-card-wrapper" do %>
  <%= link_to manager_order_path(order), class: "order-card order-card--#{order.status}" do %>
    <!-- existing card body unchanged -->
  <% end %>
<% end %>
```

### SCSS

Add to `app/assets/stylesheets/components/_order_card.scss`: `.order-card-wrapper { display: contents; }` so the wrapper has no visual footprint and the column's flex/grid spacing is preserved.

## Security and authorization

The signed channel name `"manager_kanban"` is rendered only inside `Manager::OrdersController#index`, which is gated by `require_manager`. A rider or anonymous visitor never receives the signed name in HTML.

**Residual risk:** a rider with access to a shared machine could copy the signed name and resubscribe from another client. Data exposed: recipient name/phone, address, items, total, status. Sensitive but not credential-grade. Accepted for this iteration.

**Hardening (future, out of scope):**
- Switch to per-user streams: `turbo_stream_from current_user, :kanban` in the view, and broadcast with `User.manager.find_each { |m| broadcast_*_to([m, :kanban], ...) }`. Each manager gets a session-authorized channel.
- Or override `Turbo::StreamsChannel#subscribed` to verify `current_user.manager?` from the Action Cable connection.

## Failure modes

- **Manager loses Action Cable, reconnects:** missed broadcasts are not replayed (Solid Cable does not persist for redelivery). A manual page refresh re-renders authoritative state from the controller. Documented limitation.
- **Two transitions in rapid succession:** each broadcast carries fresh `COUNT` results, so counts converge to ground truth regardless of order.
- **Partial broadcast received (network blip mid-transition):** Turbo Stream `remove` by id is idempotent; in the worst case a card appears duplicated or a counter is stale until the next event or refresh. No catastrophic DOM corruption.

## Testing

### Model (`test/models/order_test.rb`)

- `mark_en_route!` instantiates `KanbanBroadcaster` with `previous_status = "assigned"` and calls it (mock).
- `mark_delivered!` does likewise with `previous_status = "en_route"`.
- `order.update(rider: rider)` does not invoke the broadcaster (no status change).
- A direct status write outside the whitelist (`pending → assigned` via `assign_to!`) does not invoke the broadcaster.

### Broadcaster (`test/broadcasters/kanban_broadcaster_test.rb`, new directory)

- `assigned → en_route`: `assert_broadcasts "manager_kanban", 4` (remove + insert + 2 counts).
- `en_route → delivered`: `assert_broadcasts "manager_kanban", 5` (the above + active_count).
- Each stream's `action` and `target` are verified by parsing the streamed payload (or `assert_turbo_stream` from `turbo-rails` if available).

### System (`test/system/manager_kanban_live_test.rb`)

- Sign in as a manager in one Capybara session, visit `/manager/orders`.
- Within the same test, call `order.mark_en_route!` on an existing assigned order (the commit fires the broadcast).
- Capybara waits and asserts the card is now inside `#orders_en_route`, gone from `#orders_assigned`, and counts reflect the change.
- Repeat for `mark_delivered!`, asserting the active count badge updates too.

System tests are not part of the default CI run (per `CLAUDE.md`); they run locally with `bin/rails test:system`. Model + broadcaster tests provide the CI-level coverage.

## Files touched

**New:**
- `app/broadcasters/kanban_broadcaster.rb`
- `app/views/manager/orders/_active_count.html.erb`
- `app/views/manager/orders/_column_count.html.erb`
- `test/broadcasters/kanban_broadcaster_test.rb`
- `test/system/manager_kanban_live_test.rb`

**Modified:**
- `app/models/order.rb` — callback
- `app/views/manager/orders/index.html.erb` — subscription, stable ids, partial extraction
- `app/views/manager/orders/_card.html.erb` — `dom_id` wrapper
- `app/assets/stylesheets/components/_order_card.scss` — `.order-card-wrapper { display: contents; }`
- `test/models/order_test.rb` — broadcaster invocation tests
