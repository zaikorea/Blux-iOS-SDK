# Blux iOS SDK 행동데이터 연동 안내 문서

### Installation

- Blux iOS SDK는 Swift Package Manager로 배포합니다. CocoaPods 공용 저장소(Trunk)가 2026-12-02부터 새 버전을 받지 않아, 0.6.32부터는 Trunk에 올라가지 않습니다. CocoaPods를 쓰는 프로젝트는 아래 CocoaPods 항목처럼 git 태그로 받습니다.

#### Swift Package Manager

1. Xcode에서 **File > Add Package Dependencies...** 를 엽니다.
2. 검색창에 `https://github.com/zaikorea/Blux-iOS-SDK.git` 을 입력합니다.
3. **Dependency Rule**을 **Exact Version**으로 두고 사용할 버전을 입력합니다.
4. `BluxClient`를 앱 타겟에 추가합니다.
5. 알림 익스텐션 타겟의 **General > Frameworks and Libraries**에도 `BluxClient`를 추가합니다.

#### CocoaPods

`Podfile`의 `pod 'BluxClient'` 줄을 모두 아래처럼 바꾸고 `pod install`을 실행합니다. 앱 타겟과 알림 익스텐션 타겟 중 한쪽만 바꾸면 `pod install`이 실패합니다. 버전을 올릴 때는 태그를 바꿉니다.

```ruby
pod 'BluxClient', :git => 'https://github.com/zaikorea/Blux-iOS-SDK.git', :tag => '0.6.32'
```

### **Initialize**

---

- 필요 변수 : `Application ID`, `API 키`
- setLogLevel 을 제외한 다른 모든 메소드는 `initialize`로 SDK가 초기화 된 이후에 호출해야 합니다.

```swift
BluxClient.setLogLevel()
BluxClient.initialize(launchOptions, bluxApplicationId: BLUX_APPLICATION_ID, bluxAPIKey: BLUX_API_KEY) { error in
  if let error = error {
    print("BluxClient initialize error: \(error)")
  } else {
    BluxClient.signIn(userId: "USER_ID")
  }
}
```

### signIn

- 회원 유저에 대해서 부여하고 계시는 유저 ID를 넘겨주시면 됩니다.
- Blux 서비스에서 같은 `UserId`를 가지는 유저는 같은 유저로 식별됩니다.
- 비회원 유저에서 회원 유저로 식별되는 시점에 아래 함수를 호출해주세요.
- 회원 유저가 앱을 실행하는 시점 (자동 로그인이 되어 있는 경우)에도 `initialize` 메소드 호출 이후에 실행되어야 합니다.

```swift
BluxClient.signIn(userId: "USER_ID")
```

### signOut

- 유저가 서비스에서 로그아웃 한 경우 호출해주시면 됩니다.
- signIn 함수와 함께 유저들을 더 잘 식별하기 위해 사용됩니다.

```swift
BluxClient.signOut()
```

### sendEvent

#### 상품 상세 페이지 진입

: 유저가 제품 상세보기 페이지에 들어가거나, 영상을 시청하는 등 클릭을 통해 어떠한 아이템에 대해 관심을 보이는 행동을 보일 때 사용 가능한 이벤트입니다.

---

```swift
let eventRequest = try AddProductDetailViewEvent.Builder(itemId: "ITEM_ID").build()
BluxClient.sendEvent(eventRequest)
```

#### 상품 좋아요

: 유저가 제품이나 영상 등에 좋아요를 누르거나, 찜을 해두는 등 적극적인 관심을 보이는 행동을 할 때 사용 가능한 이벤트입니다.

---

```swift
let eventRequest = try AddLikeEvent.Builder(itemId: "ITEM_ID").build()
BluxClient.sendEvent(eventRequest)
```

#### 상품 장바구니 담기

: 이커머스에서 유저가 제품을 장바구니에 담는 행동을 할 때 사용 가능한 이벤트입니다.

---

```swift
let eventRequest = try AddCartaddEvent.Builder(itemId: "ITEM_ID").build()
BluxClient.sendEvent(eventRequest)
```

#### 상품 구매

: 유저가 제품을 구매했을 때 사용 가능한 이벤트입니다. 추가 인풋으로 `price`가 요구되며, 제품의 구매 당시 가격을 기록하면 됩니다.

---

- **_동일 상품 복수 구매_**
  - paidAmount 파라미터의 경우, 캠페인을 통한 성과 집계에 사용되는 값입니다.

```swift
let eventRequest = try AddOrderEvent.Builder()
                .addItem(id: "test_item_1", price: 1000, quantity: 1)
                .orderAmount(12000)
                .paidAmount(20000)
                .orderId("test_order_id")
                .build()
BluxClient.sendEvent(eventRequest)
```

```swift
// 복수 상품을 구매한 경우
let eventRequest = try AddOrderEvent.Builder()
                .addItem(id: "test_item_1", price: 1000, quantity: 1)
                .addItem(id: "test_item_2", price: 2000, quantity: 2)
                .orderAmount(12000)
                .paidAmount(20000)
                .orderId("test_order_id")
                .build()
BluxClient.sendEvent(eventRequest)
```
