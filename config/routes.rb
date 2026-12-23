Rails.application.routes.draw do
  resources :users, only: [:index, :show, :new, :create, :edit, :update, :destroy]
  resources :organization_memberships, only: [:index, :create, :destroy]

  get "/me", to: "users#me"

  resources :organizations, only: [:index, :show, :new, :create, :edit, :update, :destroy] do
    get "users", to: "organizations#users"
  end

  resources :organization_transactions,
            controller: :organization_transactions do
    collection do
      get :summary
      get :history_summary
    end
  end

  resources :personal_transactions,
            controller: :personal_transactions do
    collection do
      get :summary
      get :history_summary
    end
  end

  post "/login", to: "logins#create"

  # ============================================================
  # 個人口座
  # ============================================================

  resources :personal_accounts,
            controller: :personal_accounts,
            only: [
              :index,
              :show,
              :create,
              :update,
              :destroy
            ] do
    collection do
      post :transfer
    end

    member do
      patch :add_balance
      patch :subtract_balance
      get :operations
    end
  end

  # ============================================================
  # 組織口座
  # ============================================================

  resources :organization_accounts,
            controller: :organization_accounts,
            only: [:index, :show, :create] do
    collection do
      post :transfer
    end

    member do
      patch :add_balance
      patch :subtract_balance
    end
  end

  # ============================================================
  # 銀行
  # ============================================================

  resources :banks, only: [:index]

  # ============================================================
  # AIチャット
  # ============================================================

  post "/chat", to: "chat#create"
  post "/personal_chat", to: "personal_chat#create"

  # ============================================================
  # ヘルスチェック
  # ============================================================

  get "/health", to: "health#show"
  get "/health/user", to: "health#user", as: :health_user

  get "/health/organization",
      to: "health#organization",
      as: :health_organization

  get "/health/organization_users",
      to: "health#organization_users",
      as: :health_organization_users

  get "/health/personal_transactions",
      to: "health#personal_transactions",
      as: :health_personal_transactions

  get "/health/organization_transactions",
      to: "health#organization_transactions",
      as: :health_organization_transactions

  get "/health/personal_accounts",
      to: "health#personal_accounts",
      as: :health_personal_accounts

  get "/health/organization_accounts",
      to: "health#organization_accounts",
      as: :health_organization_accounts

  get "/health/banks",
      to: "health#banks",
      as: :health_banks

  get "/health/ai",
      to: "health#ai",
      as: :health_ai

  get "health/ai/status",
      to: "health#ai_status"

  # ============================================================
  # メンテナンス状態
  # ============================================================

  get "/maintenance/status", to: "maintenance_status#show"

  # ============================================================
  # 管理者機能
  # ============================================================

  namespace :admin do
    get "dashboard", to: "dashboard#show"

    resources :users, only: [:index, :show] do
      member do
        patch :suspend
        patch :restore
        post :force_logout
      end
    end

    resources :organizations, only: [:index, :show, :destroy]
    resources :transactions, only: [:index, :show]
    resources :scans, only: [:index, :show, :create]

    # システム状態
    get "system/status", to: "system#status"
    get "system/errors", to: "system#errors"

    # メンテナンス
    get "maintenance", to: "maintenance#show"
    patch "maintenance", to: "maintenance#update"
    post "maintenance/logout_all", to: "maintenance#logout_all"

    # システム再起動
    post "system/restart", to: "system#restart"

    # API監視
    get "api_monitor",
        to: "api_monitor#status",
        as: :admin_api_monitor

    patch "api_monitor/maintenance",
      to: "api_monitor#update_maintenance",
      as: :admin_api_monitor_maintenance

    # ログ
    get "logs",
        to: "logs#index",
        as: :logs

    # リソース監視
    get "resources",
      to: "resources#show"
  end

  # ============================================================
  # Action Cable
  # ============================================================

  mount ActionCable.server => "/cable"
end