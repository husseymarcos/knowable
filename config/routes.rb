Rails.application.routes.draw do
  constraints(host: "www.knowablestudy.com") do
    match "*path", via: :all, to: redirect(status: 301) { |_, request|
      "https://knowablestudy.com#{request.fullpath}"
    }
    root to: redirect(status: 301) { |_, request|
      "https://knowablestudy.com#{request.fullpath}"
    }, as: :www_root_redirect
  end

  get "up" => "rails/health#show", as: :rails_health_check
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker, defaults: { format: :js }
  get "class-reminders-worker.js" => "rails/pwa#service_worker", defaults: { format: :js }
  if Rails.env.local?
    get "design-system", to: "design_system#show", as: :design_system
  end
  get "pricing", to: "pages#pricing"
  get "privacy", to: "pages#privacy"
  get "samples/lessons/:topic", to: "pages#sample_lesson", as: :sample_lesson
  get "samples/big-o.pdf", to: "pages#sample_pdf", as: :sample_summary_pdf, format: false
  get "samples/big-o", to: "pages#sample_summary", as: :sample_summary, format: false
  get "lecture-slides-to-study-plan", to: "pages#lecture_slides_to_study_plan", as: :lecture_slides_to_study_plan
  get "exam-study-plan-maker", to: "pages#exam_study_plan_maker", as: :exam_study_plan_maker
  get "compare/gemini-notebook", to: "pages#compare_gemini_notebook", as: :compare_gemini_notebook
  get "compare/studyfetch", to: "pages#compare_studyfetch", as: :compare_studyfetch
  get "pdf-summarizer", to: redirect("/lecture-slides-to-study-plan", status: 301), as: :pdf_summarizer
  get "study-guide-maker", to: redirect("/exam-study-plan-maker", status: 301), as: :study_guide_maker
  get "login", to: "sessions#new", as: :login
  get "signup", to: "sessions#new", as: :signup
  post "webhooks/lemon_squeezy", to: "billing/webhooks#create"

  resource :session, only: %i[ create destroy ]
  resource :registration, only: %i[ show create update ] do
    post :resend
  end
  resource :password_reset, only: %i[ new create edit update ]
  resources :magic_links, only: %i[ show update ]
  get "home", to: "home#show", as: :home
  get "home/signature", to: "home/signatures#show", as: :home_signature
  resource :dismissal, only: %i[ create destroy ]
  get "calendar", to: "calendar#show", as: :calendar
  post "calendar/class_days", to: "calendar/class_days#create", as: :calendar_class_days
  resource :exam_period, only: %i[create update destroy] do
    patch :end_early
  end
  resources :exams, only: [] do
    resource :check_in, only: %i[update destroy], controller: "exam_check_ins"
  end
  resource :search, only: :show
  resource :push_subscription, only: %i[show create destroy]
  resource :onboarding, only: %i[ show create update ] do
    resource :completion, only: :create, module: :onboardings
    resource :signature, only: :show, module: :onboardings
  end
  resource :study_preferences, only: :update
  resources :courses, only: %i[index show new create update destroy] do
    resource :study_plan_signature, only: :show, module: :courses
    resource :materials_signature, only: :show, module: :courses
    resources :exams, only: %i[create update destroy]
    resource :learning_path, only: %i[create show] do
      post :retry
      patch :priority
      post :propose
      post :apply
    end
    resources :materials, only: :create do
      delete :destroy_all, on: :collection
    end
    resources :summaries, only: %i[index new create]
  end
  get "courses/:course_id/materials", to: redirect("/courses/%{course_id}?tab=materials")
  resources :study_sessions, only: :update
  post "study_sessions/:id/start", to: "study_sessions#create", as: :start_study_session
  get "lesson/s/:token", to: "public_lessons#show", as: :public_lesson
  resources :lessons, only: :show do
    resource :share, only: %i[create destroy], controller: "lesson_shares"
    resource :signature, only: :show, module: :lessons
    member do
      post :retry
      post :undo
      get :download
      get :reference
      post :reveal
    end
    resources :attempts, only: :create do
      post :retry, on: :member
    end
    resources :nova_messages, only: :create do
      post :retry, on: :member
    end
  end
  resources :materials, only: %i[ show destroy ] do
    resource :retry, only: :create, module: :materials
  end
  resources :summaries, only: %i[ index show destroy ] do
    resource :download, only: :show, module: :summaries
    resource :share, only: %i[ create destroy ], module: :summaries
    resource :retry, only: :create, module: :summaries
    resource :status, only: :show, module: :summaries
  end
  get "s/:token", to: "shares#show", as: :share
  get "llms.txt", to: "llms#show", as: :llms, format: false
  get "sitemap.xml", to: "sitemaps#show", as: :sitemap
  resource :settings, only: %i[ show update ]
  namespace :billing do
    resource :checkout, only: :create
    resource :portal, only: :create
  end
  root "pages#home"
end
