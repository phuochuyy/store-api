module Api
  module V1
    class StatisticsController < Api::V1::BaseController
      # Products with fewer units than this, but at least one, count as low on stock.
      LOW_STOCK_BELOW = 10

      before_action -> { authorize!(action_name, :statistics) }
      reads_from_replica admins: true

      def dashboard
        stats = {
          total_orders: Order.count,
          total_revenue: Order.not_cancelled.sum(:total_amount),
          total_products: Product.count,
          total_customers: User.where(role: 'customer').count
        }

        render_success(stats, 'Dashboard statistics retrieved successfully')
      end

      def inventory
        inventory_stats = {
          low_stock_products: stock_summary(Product.where(stock_quantity: 1...LOW_STOCK_BELOW)),
          out_of_stock_products: stock_summary(Product.where(stock_quantity: 0)),
          total_inventory_value: Product.sum('price * stock_quantity'),
          products_by_brand: Product.joins(:brand).group('brands.name').count,
          products_by_category: Product.joins(:category).group('categories.name').count
        }

        render_success(inventory_stats, 'Inventory statistics retrieved successfully')
      end

      def sales
        date_range = calculate_date_range
        return render_error('Invalid date range', :bad_request) unless date_range

        sales_stats = build_sales_stats(date_range)
        render_success(sales_stats, 'Sales statistics retrieved successfully')
      end

      private

      def calculate_date_range
        return 30.days.ago..Time.current unless params.key?(:start_date) || params.key?(:end_date)

        start_date = Date.parse(params[:start_date].to_s)
        end_date = Date.parse(params[:end_date].to_s)
        start_date.in_time_zone...end_date.next_day.in_time_zone if start_date <= end_date
      rescue Date::Error
        nil
      end

      def build_sales_stats(date_range)
        orders_in_range = Order.where(created_at: date_range)
        sales = orders_in_range.not_cancelled
        {
          total_sales: sales.sum(:total_amount),
          total_orders: orders_in_range.count,
          average_order_value: sales.average(:total_amount),
          sales_by_day: calculate_sales_by_day(sales),
          top_customers: calculate_top_customers(sales)
        }
      end

      def calculate_sales_by_day(orders)
        orders.reorder(nil).group('(orders.created_at)::date').sum(:total_amount)
      end

      # The ten customers who spent most, by the email on their orders.
      def calculate_top_customers(orders)
        orders.reorder(nil)
              .group(:customer_email, :customer_name)
              .sum(:total_amount)
              .sort_by { |_, amount| -amount }
              .first(10)
              .map { |(email, name), total| { email: email, name: name, total_sales: total } }
      end

      def stock_summary(products)
        products.order(:stock_quantity, :name).map do |product|
          { id: product.id, name: product.name, stock_quantity: product.stock_quantity }
        end
      end
    end
  end
end
