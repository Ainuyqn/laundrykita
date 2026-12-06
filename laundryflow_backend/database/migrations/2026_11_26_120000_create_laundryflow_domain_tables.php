<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // 3. customers
        Schema::create('customers', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('outlet_id')
                ->constrained('outlets')
                ->restrictOnDelete();
            $table->string('name', 150);
            $table->string('phone', 32);
            $table->text('address')->nullable();
            $table->text('notes')->nullable();
            $table->timestamps();
            $table->softDeletes();
            $table->string('sync_status', 20)->default('synced');
            $table->unsignedInteger('sync_version')->default(1);
            $table->string('device_id', 64)->nullable();

            $table->index(['outlet_id', 'name']);
            $table->index(['outlet_id', 'phone']);
            $table->index(['outlet_id', 'updated_at']);
        });

        // 4. services
        Schema::create('services', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('outlet_id')
                ->constrained('outlets')
                ->restrictOnDelete();
            $table->string('name', 150);
            $table->string('category', 32);
            $table->string('unit_type', 16); // kg | pcs
            $table->unsignedBigInteger('price');
            $table->unsignedInteger('estimated_hours')->default(48);
            $table->text('description')->nullable();
            $table->boolean('is_active')->default(true);
            $table->timestamps();
            $table->softDeletes();
            $table->string('sync_status', 20)->default('synced');
            $table->unsignedInteger('sync_version')->default(1);
            $table->string('device_id', 64)->nullable();

            $table->index(['outlet_id', 'is_active']);
            $table->index(['outlet_id', 'updated_at']);
        });

        // 5. orders
        Schema::create('orders', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('outlet_id')
                ->constrained('outlets')
                ->restrictOnDelete();
            $table->string('order_number', 48);
            $table->foreignUuid('customer_id')
                ->constrained('customers')
                ->restrictOnDelete();
            $table->string('customer_name_snapshot', 150);
            $table->string('customer_phone_snapshot', 32);
            $table->foreignUuid('created_by')
                ->nullable()
                ->constrained('users')
                ->nullOnDelete();
            $table->string('created_by_name', 150);
            $table->timestamp('transaction_date');
            $table->timestamp('estimated_completion_at');
            $table->timestamp('picked_up_at')->nullable();
            $table->string('laundry_status', 32)->default('received');
            $table->unsignedBigInteger('subtotal_amount');
            $table->unsignedBigInteger('additional_fee')->default(0);
            $table->string('additional_fee_note')->nullable();
            $table->unsignedBigInteger('discount_amount')->default(0);
            $table->unsignedBigInteger('total_amount');
            $table->unsignedBigInteger('paid_amount')->default(0);
            $table->unsignedBigInteger('remaining_amount')->default(0);
            $table->string('payment_status', 24)->default('unpaid');
            $table->text('notes')->nullable();
            $table->timestamps();
            $table->softDeletes();
            $table->string('sync_status', 20)->default('synced');
            $table->unsignedInteger('sync_version')->default(1);
            $table->string('device_id', 64)->nullable();

            $table->unique(['outlet_id', 'order_number']);
            $table->index(['outlet_id', 'laundry_status']);
            $table->index(['outlet_id', 'payment_status']);
            $table->index(['outlet_id', 'transaction_date']);
            $table->index(['outlet_id', 'updated_at']);
        });

        // 6. order_items
        Schema::create('order_items', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('order_id')
                ->constrained('orders')
                ->cascadeOnDelete();
            $table->foreignUuid('service_id')
                ->constrained('services')
                ->restrictOnDelete();
            $table->string('service_name_snapshot', 150);
            $table->string('unit_type', 16);
            $table->decimal('weight_kg', 10, 2)->default(0);
            $table->unsignedInteger('quantity')->default(0);
            $table->unsignedBigInteger('unit_price');
            $table->unsignedBigInteger('subtotal');
            $table->string('notes')->nullable();
            $table->timestamps();
            $table->softDeletes();
            $table->string('sync_status', 20)->default('synced');
            $table->unsignedInteger('sync_version')->default(1);

            $table->index(['order_id']);
        });

        // 7. order_status_histories
        Schema::create('order_status_histories', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('order_id')
                ->constrained('orders')
                ->cascadeOnDelete();
            $table->string('previous_status', 32)->nullable();
            $table->string('new_status', 32);
            $table->foreignUuid('changed_by')
                ->nullable()
                ->constrained('users')
                ->nullOnDelete();
            $table->string('changed_by_name', 150);
            $table->text('notes')->nullable();
            $table->timestamp('changed_at');
            $table->timestamps();
            $table->string('sync_status', 20)->default('synced');
            $table->string('device_id', 64)->nullable();

            $table->index(['order_id', 'changed_at']);
        });

        // 8. payments (Buku Besar Pembayaran Append-Only, restrictOnDelete)
        Schema::create('payments', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('outlet_id')
                ->constrained('outlets')
                ->restrictOnDelete();
            $table->foreignUuid('order_id')
                ->constrained('orders')
                ->restrictOnDelete();
            $table->unsignedBigInteger('amount');
            $table->string('payment_method', 24); // cash | transfer | qris
            $table->string('payment_type', 24); // dp | partial | settlement | full
            $table->timestamp('payment_date');
            $table->foreignUuid('received_by')
                ->nullable()
                ->constrained('users')
                ->nullOnDelete();
            $table->string('received_by_name', 150);
            $table->text('notes')->nullable();
            $table->timestamps();
            $table->softDeletes();
            $table->string('sync_status', 20)->default('synced');
            $table->unsignedInteger('sync_version')->default(1);
            $table->string('device_id', 64)->nullable();

            $table->index(['order_id']);
            $table->index(['outlet_id', 'payment_date']);
            $table->index(['outlet_id', 'updated_at']);
        });

        // 9. expenses
        Schema::create('expenses', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('outlet_id')
                ->constrained('outlets')
                ->restrictOnDelete();
            $table->string('title', 150);
            $table->string('category', 40);
            $table->unsignedBigInteger('amount');
            $table->timestamp('expense_date');
            $table->foreignUuid('recorded_by')
                ->nullable()
                ->constrained('users')
                ->nullOnDelete();
            $table->string('recorded_by_name', 150);
            $table->text('notes')->nullable();
            $table->timestamps();
            $table->softDeletes();
            $table->string('sync_status', 20)->default('synced');
            $table->unsignedInteger('sync_version')->default(1);
            $table->string('device_id', 64)->nullable();

            $table->index(['outlet_id', 'expense_date', 'category']);
            $table->index(['outlet_id', 'updated_at']);
        });

        // 10. settings
        Schema::create('settings', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('outlet_id')
                ->nullable()
                ->constrained('outlets')
                ->cascadeOnDelete();
            $table->string('setting_key', 100);
            $table->text('setting_value');
            $table->timestamps();
            $table->string('sync_status', 20)->default('synced');
            $table->unsignedInteger('sync_version')->default(1);

            $table->unique(['outlet_id', 'setting_key']);
        });

        // 11. sync_logs
        Schema::create('sync_logs', function (Blueprint $table) {
            $table->uuid('id')->primary();
            $table->foreignUuid('outlet_id')
                ->nullable()
                ->constrained('outlets')
                ->nullOnDelete();
            $table->string('device_id', 64);
            $table->string('entity_type', 50);
            $table->uuid('entity_id');
            $table->string('action', 24);
            $table->string('idempotency_key', 64)->unique();
            $table->string('status', 32);
            $table->unsignedInteger('retry_count')->default(0);
            $table->text('error_message')->nullable();
            $table->longText('payload_snapshot')->nullable();
            $table->timestamp('synced_at')->nullable();
            $table->timestamps();

            $table->index(['outlet_id', 'entity_type', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('sync_logs');
        Schema::dropIfExists('settings');
        Schema::dropIfExists('expenses');
        Schema::dropIfExists('payments');
        Schema::dropIfExists('order_status_histories');
        Schema::dropIfExists('order_items');
        Schema::dropIfExists('orders');
        Schema::dropIfExists('services');
        Schema::dropIfExists('customers');
    }
};
