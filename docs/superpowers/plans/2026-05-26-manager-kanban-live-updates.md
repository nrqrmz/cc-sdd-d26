# Manager Kanban Live Updates — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a rider transitions an order to `en_route` or `delivered`, the manager kanban at `/manager/orders` updates in real time over Turbo Streams + Solid Cable — cards move between columns, column counts adjust, and the active-orders badge refreshes without a page reload.

**Architecture:** An `after_update_commit` callback on `Order` delegates to a `KanbanBroadcaster` PORO that emits 4–5 explicit Turbo Stream actions (remove + prepend + count refreshes) to a single channel `"manager_kanban"`. The manager index view subscribes via `turbo_stream_from`. Stable DOM ids on cards, column containers, and counters make targeted updates possible.

**Tech Stack:** Rails 8.1, turbo-rails 2.x, Solid Cable (DB-backed Action Cable), Minitest + ActionCable::TestHelper, Capybara/Selenium for system tests.

**Spec:** `docs/superpowers/specs/2026-05-26-manager-kanban-live-updates-design.md`

## File Structure

**New files:**
- `app/broadcasters/kanban_broadcaster.rb` — orchestrates the 4–5 Turbo Stream broadcasts per transition
- `app/views/manager/orders/_active_count.html.erb` — header badge partial, re-rendered on `en_route → delivered`
- `app/views/manager/orders/_column_count.html.erb` — per-column count partial, re-rendered on every transition
- `test/broadcasters/kanban_broadcaster_test.rb` — broadcaster unit tests
- `test/system/manager_kanban_live_test.rb` — end-to-end system test

**Modified files:**
- `app/models/order.rb` — `after_update_commit` callback
- `app/views/manager/orders/index.html.erb` — `turbo_stream_from`, stable ids, use new partials
- `app/views/manager/orders/_card.html.erb` — wrap in `dom_id(order)` div
- `app/assets/stylesheets/components/_order_card.scss` — `.order-card-wrapper { display: contents; }`
- `test/models/order_test.rb` — broadcast assertions on `mark_en_route!` and `mark_delivered!`

---

### Task 1: Extract count partials and add stable ids to the index view

**Files:**
- Create: `app/views/manager/orders/_active_count.html.erb`
- Create: `app/views/manager/orders/_column_count.html.erb`
- Modify: `app/views/manager/orders/index.html.erb`

- [ ] **Step 1: Create the `_active_count` partial**

Create `app/views/manager/orders/_active_count.html.erb` with:

```erb
<p id="active_count" class="board__sub"><%= count %> órdenes activas</p>
```

- [ ] **Step 2: Create the `_column_count` partial**

Create `app/views/manager/orders/_column_count.html.erb` with:

```erb
<span id="count_<%= status %>" class="kanban-column__count"><%= count %></span>
```

- [ ] **Step 3: Update the index view to use the partials and add `orders_<status>` containers**

Replace the body of `app/views/manager/orders/index.html.erb` with:

```erb
<% content_for :title, "Tablero de órdenes" %>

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

- [ ] **Step 4: Run the existing test suite to confirm no regression**

Run: `bin/rails test`
Expected: all tests pass (this is a refactor; behavior unchanged).

- [ ] **Step 5: Boot the server and visually check the kanban**

Run: `bin/dev` in one shell. Sign in as a manager, open `/manager/orders`, confirm layout unchanged. In DevTools, confirm the new elements exist:
- `#active_count`
- `#count_pending`, `#count_assigned`, `#count_en_route`, `#count_delivered`
- `#orders_pending`, `#orders_assigned`, `#orders_en_route`, `#orders_delivered`

Stop the server with Ctrl+C.

- [ ] **Step 6: Commit**

```bash
git add app/views/manager/orders/index.html.erb app/views/manager/orders/_active_count.html.erb app/views/manager/orders/_column_count.html.erb
git commit -m "Extract count partials and add stable ids to manager kanban"
```

---

### Task 2: Wrap each card with `dom_id` and add neutral SCSS wrapper

**Files:**
- Modify: `app/views/manager/orders/_card.html.erb`
- Modify: `app/assets/stylesheets/components/_order_card.scss`

- [ ] **Step 1: Wrap the card partial in a `dom_id` div**

Replace `app/views/manager/orders/_card.html.erb` with:

```erb
<%= tag.div id: dom_id(order), class: "order-card-wrapper" do %>
  <%= link_to manager_order_path(order), class: "order-card order-card--#{order.status}" do %>
    <div class="order-card__top">
      <span class="status-pill status-pill--<%= order.status %>">
        <span class="status-pill__dot"></span>
        <%= Manager::OrdersController::STATUS_LABELS[order.status] %>
      </span>
      <span class="order-card__time"><%= time_ago_in_words(order.created_at) %></span>
    </div>

    <div class="order-card__name"><%= order.recipient_name %></div>

    <div class="order-card__addr">
      <i class="fa-solid fa-location-dot"></i>
      <%= order.address %>
    </div>

    <div class="order-card__items">
      <%= order.order_items.map { |i| "#{i.quantity}× #{i.product.name}" }.join(" · ") %>
    </div>

    <hr class="order-card__sep">

    <div class="order-card__bottom">
      <% if order.rider %>
        <span class="order-card__rider"><%= order.rider.email.split("@").first %></span>
      <% else %>
        <span class="order-card__unassigned">Sin asignar</span>
      <% end %>
      <span class="order-card__total">$<%= number_with_delimiter(order.total) %></span>
    </div>
  <% end %>
<% end %>
```

- [ ] **Step 2: Add the SCSS rule so the wrapper has no visual footprint**

Open `app/assets/stylesheets/components/_order_card.scss` and append at the bottom of the file:

```scss
.order-card-wrapper {
  display: contents;
}
```

- [ ] **Step 3: Run the existing tests**

Run: `bin/rails test`
Expected: all green.

- [ ] **Step 4: Boot the server and confirm cards still render correctly**

Run: `bin/dev`. Visit `/manager/orders`. Cards must look identical to before. In DevTools, each card has `id="order_<id>"` (e.g., `order_3`) on its wrapper div.

Stop the server with Ctrl+C.

- [ ] **Step 5: Commit**

```bash
git add app/views/manager/orders/_card.html.erb app/assets/stylesheets/components/_order_card.scss
git commit -m "Wrap order card with dom_id for Turbo Stream targeting"
```

---

### Task 3: Add `KanbanBroadcaster` with TDD

**Files:**
- Create: `app/broadcasters/kanban_broadcaster.rb`
- Create: `test/broadcasters/kanban_broadcaster_test.rb`

- [ ] **Step 1: Write the failing broadcaster tests**

Create `test/broadcasters/kanban_broadcaster_test.rb`:

```ruby
require "test_helper"

class KanbanBroadcasterTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @stream = Turbo::StreamsChannel.signed_stream_name(KanbanBroadcaster::STREAM)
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bin/rails test test/broadcasters/kanban_broadcaster_test.rb`
Expected: FAIL with `NameError: uninitialized constant KanbanBroadcaster` (or similar — the class doesn't exist yet).

- [ ] **Step 3: Create the broadcaster implementation**

Create `app/broadcasters/kanban_broadcaster.rb`:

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

- [ ] **Step 4: Run the broadcaster tests, expect pass**

Run: `bin/rails test test/broadcasters/kanban_broadcaster_test.rb`
Expected: 4 runs, 0 failures, 0 errors.

If the `remove` or `prepend` content assertions fail because `capture_broadcasts` returns payloads in a different shape (parsed JSON vs. raw HTML), inspect one payload with `puts payloads.first.inspect` and adjust the matchers — the broadcasted HTML always contains `action="remove"` and `target="order_<id>"` as attributes on the `<turbo-stream>` element somewhere in the string representation.

- [ ] **Step 5: Run the full test suite to confirm no regression**

Run: `bin/rails test`
Expected: all green.

- [ ] **Step 6: Commit**

```bash
git add app/broadcasters/kanban_broadcaster.rb test/broadcasters/kanban_broadcaster_test.rb
git commit -m "Add KanbanBroadcaster for manager-kanban Turbo Stream broadcasts"
```

---

### Task 4: Wire up the `Order` callback with TDD

**Files:**
- Modify: `app/models/order.rb`
- Modify: `test/models/order_test.rb`

- [ ] **Step 1: Write failing model tests for the callback**

Append to `test/models/order_test.rb` before the trailing `private`/`end` block, so they live alongside the other tests (place them right after the `"mark_en_route! requires assigned, mark_delivered! requires en_route"` test):

```ruby
test "mark_en_route! broadcasts 4 streams to manager_kanban" do
  include_action_cable_test_helper!
  rider = User.create!(email: "r_bcast@example.com", password: "password123", role: :rider)
  order = create_order
  order.assign_to!(rider)

  stream = Turbo::StreamsChannel.signed_stream_name(KanbanBroadcaster::STREAM)
  assert_broadcasts(stream, 4) { order.mark_en_route! }
end

test "mark_delivered! broadcasts 5 streams to manager_kanban" do
  include_action_cable_test_helper!
  rider = User.create!(email: "r_bcast2@example.com", password: "password123", role: :rider)
  order = create_order
  order.assign_to!(rider)
  order.mark_en_route!

  stream = Turbo::StreamsChannel.signed_stream_name(KanbanBroadcaster::STREAM)
  assert_broadcasts(stream, 5) { order.mark_delivered! }
end

test "assign_to! does not broadcast (status change is out of scope)" do
  include_action_cable_test_helper!
  rider = User.create!(email: "r_bcast3@example.com", password: "password123", role: :rider)
  order = create_order

  stream = Turbo::StreamsChannel.signed_stream_name(KanbanBroadcaster::STREAM)
  assert_broadcasts(stream, 0) { order.assign_to!(rider) }
end

test "update without status change does not broadcast" do
  include_action_cable_test_helper!
  rider = User.create!(email: "r_bcast4@example.com", password: "password123", role: :rider)
  order = create_order
  order.assign_to!(rider)

  stream = Turbo::StreamsChannel.signed_stream_name(KanbanBroadcaster::STREAM)
  assert_broadcasts(stream, 0) { order.update!(recipient_name: "Otra persona") }
end
```

Then add this helper method at the bottom of `OrderTest` (alongside the existing `private` block — after `create_order`):

```ruby
def include_action_cable_test_helper!
  return if self.class.include?(ActionCable::TestHelper)
  self.class.include ActionCable::TestHelper
end
```

(Including the helper inline avoids modifying `test_helper.rb` and is scoped to this file.)

- [ ] **Step 2: Run model tests to verify the four new tests fail**

Run: `bin/rails test test/models/order_test.rb`
Expected: the four new tests fail with `Expected 4 broadcasts ... 0 broadcasts` (and similar) because the callback isn't wired up yet. All other tests still pass.

- [ ] **Step 3: Add the `after_update_commit` callback to `Order`**

Open `app/models/order.rb`. Add the callback declaration immediately after the existing `geocoded_by`/`after_validation` callbacks, before the `def total` method:

```ruby
after_update_commit :broadcast_kanban_transition
```

Then in the `private` section (after the existing `must_have_at_least_one_item`), add:

```ruby
def broadcast_kanban_transition
  return unless saved_change_to_status?
  return unless %w[en_route delivered].include?(status)

  KanbanBroadcaster.new(self, saved_change_to_status.first).call
end
```

The full diff to `Order` after this step is two additions: the `after_update_commit` line near the top, and the `broadcast_kanban_transition` private method at the bottom.

- [ ] **Step 4: Run the model tests, expect all green**

Run: `bin/rails test test/models/order_test.rb`
Expected: 0 failures, 0 errors. The four new tests pass; existing tests still pass.

- [ ] **Step 5: Run the full test suite**

Run: `bin/rails test`
Expected: all green across models, controllers, integration, broadcasters.

- [ ] **Step 6: Commit**

```bash
git add app/models/order.rb test/models/order_test.rb
git commit -m "Broadcast manager-kanban Turbo Streams on rider transitions"
```

---

### Task 5: Subscribe the index view to the `manager_kanban` stream

**Files:**
- Modify: `app/views/manager/orders/index.html.erb`

- [ ] **Step 1: Add the subscription line at the top of the index view**

Open `app/views/manager/orders/index.html.erb`. Add this line on a new line **after** the `<% content_for :title, ... %>` line and **before** `<div class="board">`:

```erb
<%= turbo_stream_from "manager_kanban" %>
```

- [ ] **Step 2: Run the full test suite**

Run: `bin/rails test`
Expected: all green.

- [ ] **Step 3: End-to-end manual verification**

Run: `bin/dev`. In two browser windows:
- Window A: sign in as a manager, open `/manager/orders`. Open DevTools → Network → WS. You should see a websocket connection to `/cable` and a `subscribe` frame for a signed `manager_kanban` stream.
- Window B: sign in as a rider with at least one assigned order, open `/rider/orders`. Click "En camino" on an order.

Switch to Window A: within ~1 second the card should disappear from the "Asignada" column, appear at the top of "En camino", and both column counts should update. The "X órdenes activas" badge stays unchanged (en_route is still active).

Repeat with "Entregada": card moves to "Entregada", active count decrements by 1.

Stop the server with Ctrl+C.

- [ ] **Step 4: Commit**

```bash
git add app/views/manager/orders/index.html.erb
git commit -m "Subscribe manager kanban index to manager_kanban Turbo stream"
```

---

### Task 6: System test for end-to-end live updates

**Files:**
- Create: `test/system/manager_kanban_live_test.rb`

- [ ] **Step 1: Inspect the existing system test setup**

Run: `ls test/system/ 2>/dev/null; cat test/application_system_test_case.rb 2>/dev/null`
If `test/system/` does not exist, or `application_system_test_case.rb` doesn't exist, create the base class first by running `bin/rails g system_test placeholder` and then deleting the generated placeholder file (keep `application_system_test_case.rb`).

- [ ] **Step 2: Write the system test**

Create `test/system/manager_kanban_live_test.rb`:

```ruby
require "application_system_test_case"

class ManagerKanbanLiveTest < ApplicationSystemTestCase
  setup do
    @manager = User.create!(email: "manager_live@example.com", password: "password123", role: :manager)
    @rider = User.create!(email: "rider_live@example.com", password: "password123", role: :rider)
    @product = Product.create!(name: "Margarita", price: 150)
  end

  test "card moves between columns when status transitions to en_route then delivered" do
    order = build_assigned_order

    sign_in_as @manager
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

  def sign_in_as(user)
    visit new_user_session_path
    fill_in "Email", with: user.email
    fill_in "Password", with: "password123"
    click_button "Log in"
  end

  def dom_id(record)
    ActionView::RecordIdentifier.dom_id(record)
  end
end
```

Note: the form button label "Log in" may differ. If sign-in fails, inspect `app/views/devise/sessions/new.html.erb` and use the actual submit button label.

- [ ] **Step 3: Run the system test**

Run: `bin/rails test:system test/system/manager_kanban_live_test.rb`
Expected: 1 run, 0 failures. The browser (headless Chrome by default) opens the kanban, the broadcast arrives, and the assertions pass.

If the test fails because the Capybara session opens a separate process whose `test` cable adapter is isolated from the test process: change the cable adapter for system tests by adding to `test/application_system_test_case.rb`:

```ruby
ENV["RAILS_ENV"] = "test"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 1400]
end
```

…and ensure `config/cable.yml`'s `test:` entry stays as `adapter: test`. The Rails test runner shares the `test` adapter across the in-test process and the Puma-spawned web server via the in-memory adapter when both run within the same process (Rails 8 default for system tests).

- [ ] **Step 4: Commit**

```bash
git add test/system/manager_kanban_live_test.rb test/application_system_test_case.rb
git commit -m "Add system test for live manager kanban updates"
```

(If `application_system_test_case.rb` was not modified, omit it from the `git add`.)

---

### Task 7: Final verification with the project's CI script

**Files:** none

- [ ] **Step 1: Run the full CI pipeline locally**

Run: `bin/ci`
Expected: setup, RuboCop, bundler-audit, importmap audit, brakeman, full test suite, and `db:seed:replant` all green.

If RuboCop flags any of the new files (most likely cosmetic style issues), apply the suggested fixes with `bin/rubocop -a` and re-run `bin/ci`.

- [ ] **Step 2: If `bin/ci` made any auto-fixes, commit them**

```bash
git status
# If files were modified by `rubocop -a`:
git add -p
git commit -m "Apply RuboCop autocorrections"
```

- [ ] **Step 3: Hand off**

Print a summary: which files were created/modified, total commits added, any deferred concerns (e.g., the security hardening note from the spec is still open).
