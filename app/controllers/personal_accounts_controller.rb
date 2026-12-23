class PersonalAccountsController < ApplicationController
  before_action :logged_in_user

  # ============================================================
  # 口座一覧
  # ============================================================

  def index
    accounts =
      personal_accounts
        .includes(:bank)

    render json:
      accounts.map { |account| account_json(account) }
  end

  # ============================================================
  # 口座詳細
  # ============================================================

  def show
    account =
      personal_accounts.find(params[:id])

    render json:
      account_json(account)
  end

  # ============================================================
  # 口座登録
  # ============================================================

  def create
    account =
      @current_user.accounts.build(
        account_params
      )

    account.account_scope = "personal"
    account.organization_id = nil

    if account.save
      render json:
        account_json(account),
        status: :created
    else
      render json: {
        errors:
          account.errors.full_messages
      }, status: :unprocessable_entity
    end
  end

  # ============================================================
  # 口座編集
  # ============================================================

  def update
    account =
      personal_accounts.find(params[:id])

    # 残高は編集対象に含めない
    if account.update(
      personal_account_update_params
    )
      render json:
        account_json(account)
    else
      render json: {
        errors:
          account.errors.full_messages
      }, status: :unprocessable_entity
    end

  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "口座が見つかりません"
    }, status: :not_found
  end

  # ============================================================
  # 口座削除
  # ============================================================

  def destroy
    account = nil
    deletion_errors = []

    Account.transaction do
      # 口座をロックして削除処理中の残高変更を防ぐ
      account =
        personal_accounts
          .lock
          .find(params[:id])

      # 取引履歴の確認
      if account.transactions.exists?
        deletion_errors << 
          "取引履歴がある口座は削除できません"
      end

      # 残高操作履歴の確認
      operation_exists =
        AccountOperation
          .where(
            "account_id = :id OR from_account_id = :id OR to_account_id = :id",
            id: account.id
          )
          .exists?

      if operation_exists
        deletion_errors <<
          "残高操作履歴がある口座は削除できません"
      end

      # 残高の確認
      unless account.balance.to_d.zero?
        deletion_errors <<
          "残高が0円ではない口座は削除できません"
      end

      # すべての条件を満たした場合だけ削除
      if deletion_errors.empty?
        account.destroy!
      end
    end

    if deletion_errors.any?
      render json: {
        errors: deletion_errors
      }, status: :conflict

      return
    end

    render json: {
      message: "口座を削除しました",
      account_id: account.id
    }, status: :ok

  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "口座が見つかりません"
    }, status: :not_found

  rescue ActiveRecord::InvalidForeignKey
    render json: {
      error: "関連するデータがあるため口座を削除できません"
    }, status: :conflict

  rescue ActiveRecord::RecordNotDestroyed
    render json: {
      error: "口座を削除できませんでした"
    }, status: :unprocessable_entity
  end

  # ============================================================
  # 残高加算
  # ============================================================

  def add_balance
    amount = operation_amount

    if amount.nil? || amount <= 0
      render_operation_error(
        "金額は1円以上で入力してください"
      )
      return
    end

    account = nil

    Account.transaction do
      account =
        personal_accounts
          .lock
          .find(params[:id])

      balance_before =
        account.balance.to_d

      balance_after =
        balance_before + amount

      account.update!(
        balance: balance_after
      )

      # 残高変更と同じトランザクションで履歴保存
      AccountOperation.create!(
        user: @current_user,
        account: account,
        operation_type: "deposit",
        amount: amount,
        balance_before: balance_before,
        balance_after: balance_after
      )
    end

    render json:
      account_json(account)

  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "口座が見つかりません"
    }, status: :not_found

  rescue ActiveRecord::RecordInvalid => e
    render json: {
      errors:
        e.record.errors.full_messages
    }, status: :unprocessable_entity
  end

  # ============================================================
  # 残高減算
  # ============================================================

  def subtract_balance
    amount = operation_amount

    if amount.nil? || amount <= 0
      render_operation_error(
        "金額は1円以上で入力してください"
      )
      return
    end

    account = nil
    insufficient_balance = false

    Account.transaction do
      account =
        personal_accounts
          .lock
          .find(params[:id])

      balance_before =
        account.balance.to_d

      if balance_before < amount
        insufficient_balance = true
      else
        balance_after =
          balance_before - amount

        account.update!(
          balance: balance_after
        )

        # 残高変更と同じトランザクションで履歴保存
        AccountOperation.create!(
          user: @current_user,
          account: account,
          operation_type: "withdrawal",
          amount: amount,
          balance_before: balance_before,
          balance_after: balance_after
        )
      end
    end

    if insufficient_balance
      render_operation_error(
        "口座残高が不足しています"
      )
      return
    end

    render json:
      account_json(account)

  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "口座が見つかりません"
    }, status: :not_found

  rescue ActiveRecord::RecordInvalid => e
    render json: {
      errors:
        e.record.errors.full_messages
    }, status: :unprocessable_entity
  end

  # ============================================================
  # 口座間振替
  # ============================================================

  def transfer
    from_account_id =
      params[:from_account_id].to_i

    to_account_id =
      params[:to_account_id].to_i

    amount = operation_amount

    if from_account_id == to_account_id
      render_operation_error(
        "同じ口座には移動できません"
      )
      return
    end

    if amount.nil? || amount <= 0
      render_operation_error(
        "金額は1円以上で入力してください"
      )
      return
    end

    from_account = nil
    to_account = nil
    insufficient_balance = false

    Account.transaction do
      # ID順にロックしてデッドロックを防ぐ
      locked_accounts =
        personal_accounts
          .where(
            id: [
              from_account_id,
              to_account_id
            ]
          )
          .order(:id)
          .lock
          .to_a

      if locked_accounts.length != 2
        raise ActiveRecord::RecordNotFound
      end

      from_account =
        locked_accounts.find do |account|
          account.id == from_account_id
        end

      to_account =
        locked_accounts.find do |account|
          account.id == to_account_id
        end

      from_balance_before =
        from_account.balance.to_d

      to_balance_before =
        to_account.balance.to_d

      if from_balance_before < amount
        insufficient_balance = true
      else
        from_balance_after =
          from_balance_before - amount

        to_balance_after =
          to_balance_before + amount

        from_account.update!(
          balance: from_balance_after
        )

        to_account.update!(
          balance: to_balance_after
        )

        # 振替は1操作につき1履歴レコード
        AccountOperation.create!(
          user: @current_user,
          operation_type: "transfer",
          amount: amount,

          from_account: from_account,
          to_account: to_account,

          from_balance_before:
            from_balance_before,

          from_balance_after:
            from_balance_after,

          to_balance_before:
            to_balance_before,

          to_balance_after:
            to_balance_after
        )
      end
    end

    if insufficient_balance
      render_operation_error(
        "移動元の口座残高が不足しています"
      )
      return
    end

    render json: {
      message:
        "口座間の資金移動が完了しました",

      from_account:
        account_json(from_account),

      to_account:
        account_json(to_account)
    }, status: :ok

  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "口座が見つかりません"
    }, status: :not_found

  rescue ActiveRecord::RecordInvalid => e
    render json: {
      error:
        e.record.errors.full_messages
    }, status: :unprocessable_entity
  end

  # ============================================================
  # 口座操作履歴取得
  # ============================================================

  def operations
    # 自分が所有する個人口座だけを対象にする
    account =
      personal_accounts.find(params[:id])

    history =
      AccountOperation
        .where(user_id: @current_user.id)
        .where(
          "account_id = :id OR from_account_id = :id OR to_account_id = :id",
          id: account.id
        )
        .includes(
          account: :bank,
          from_account: :bank,
          to_account: :bank
        )
        .order(
          created_at: :desc,
          id: :desc
        )
        .limit(50)

    result = history.map do |operation|
      {
        id: operation.id,
        operation_type: operation.operation_type,
        amount: operation.amount,
        created_at: operation.created_at,

        # 残高調整対象
        account: operation.account && {
          id: operation.account.id,
          bank_name: operation.account.bank&.name,
          account_number: operation.account.account_number
        },

        balance_before: operation.balance_before,
        balance_after: operation.balance_after,

        # 振替元
        from_account: operation.from_account && {
          id: operation.from_account.id,
          bank_name: operation.from_account.bank&.name,
          account_number: operation.from_account.account_number
        },

        from_balance_before:
          operation.from_balance_before,

        from_balance_after:
          operation.from_balance_after,

        # 振替先
        to_account: operation.to_account && {
          id: operation.to_account.id,
          bank_name: operation.to_account.bank&.name,
          account_number: operation.to_account.account_number
        },

        to_balance_before:
          operation.to_balance_before,

        to_balance_after:
          operation.to_balance_after
      }
    end

    render json: result

  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "口座が見つかりません"
    }, status: :not_found
  end

  private

  # ============================================================
  # 自分の個人口座だけを取得
  # ============================================================

  def personal_accounts
    @current_user.accounts.where(
      account_scope: "personal"
    )
  end

  # ============================================================
  # 金額変換
  # ============================================================

  def operation_amount
    value = params[:amount]

    return nil if value.blank?

    amount = BigDecimal(value.to_s)

    amount.finite? ? amount : nil

  rescue ArgumentError, TypeError
    nil
  end

  # ============================================================
  # 操作エラー
  # ============================================================

  def render_operation_error(message)
    render json: {
      error: message
    }, status: :unprocessable_entity
  end

  # ============================================================
  # 口座JSON
  # ============================================================

  def account_json(account)
    transactions =
      account.transactions
            .where(
              transaction_scope: "personal"
            )
            .order(
              date: :desc,
              id: :desc
            )
            .limit(10)

    account.as_json(
      include: :bank
    ).merge(
      transaction_count:
        account.transactions.where(
          transaction_scope: "personal"
        ).count,

      registered_at:
        account.created_at,

      transactions:
        transactions.map do |transaction|
          {
            id: transaction.id,
            transaction_type:
              transaction.transaction_type,
            category:
              transaction.category,
            amount:
              transaction.amount,
            date:
              transaction.date.to_s,
            payment_method:
              transaction.payment_method
          }
        end
    )
  end

  # ============================================================
  # 登録パラメータ
  # ============================================================

  def account_params
    params.require(:account).permit(
      :bank_id,
      :account_number,
      :balance
    )
  end

  # ============================================================
  # 編集パラメータ
  # ============================================================

  def personal_account_update_params
    params.require(:account).permit(
      :bank_id,
      :account_number
    )
  end
end