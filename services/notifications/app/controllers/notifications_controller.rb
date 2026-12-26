# The answers are the ones that clients of the store get; it only adds the user.
class NotificationsController < ApplicationController
  before_action :set_notification, only: %i[show update destroy mark_read]

  rescue_from(ActiveRecord::RecordNotFound) { render_error('Notification not found', :not_found) }
  rescue_from Date::Error do
    render_error('start_date and end_date must be dates (YYYY-MM-DD)', :unprocessable_content)
  end

  def index
    found = filtered.order(created_at: :desc, id: :desc)
    page = Page.new(found, number: params[:page], size: params[:per_page])

    render_success({ notifications: page.records, pagination: page.about, unread_count: mine.unread.count },
                   'Notifications retrieved successfully')
  end

  def show
    render_success({ notification: @notification }, 'Notification retrieved successfully')
  end

  def update
    if @notification.update(params.expect(notification: [:notification_type, :title, :message, { metadata: {} }]))
      render_success({ notification: @notification }, 'Notification updated successfully')
    else
      render_error('Failed to update notification', :unprocessable_content, @notification.errors.full_messages)
    end
  end

  def destroy
    @notification.destroy!
    render_success(nil, 'Notification deleted successfully')
  end

  def mark_read
    @notification.update!(read: true, read_at: Time.current)
    render_success({ notification: @notification }, 'Notification marked as read')
  end

  def mark_all_read
    now = Time.current
    count = mine.unread.update_all(read: true, read_at: now, updated_at: now) # rubocop:disable Rails/SkipsModelValidations -- none
    render_success({ count: count }, "#{count} notifications marked as read")
  end

  private

  def mine
    Notification.where(user_id: params[:user_id])
  end

  def set_notification
    @notification = mine.find(params.expect(:id))
  end

  def filtered
    found = mine.where(params.permit(:notification_type, :read).compact_blank)
    dates = params.values_at(:start_date, :end_date).compact_blank.map { |date| Date.iso8601(date) }
    return found unless dates.size == 2

    found.where(created_at: dates.first.beginning_of_day..dates.last.end_of_day)
  end

  def render_success(data, message)
    render json: { success: true, data: data, message: message }.compact
  end

  def render_error(message, status, errors = nil)
    render json: { success: false, message: message, errors: errors }.compact, status: status
  end
end
