import Foundation
import React

import YooKassaPayments


@objc(YandexPayment)
class YandexPayment: RCTViewManager {
    var storedResolver: RCTPromiseResolveBlock?
    var storedRejecter: RCTPromiseRejectBlock?
    var viewController: UIViewController?

    @objc
    func show3ds(_ requestUrl: String,
                 paymentType: String,
                 clientApplicationKey: String,
                 shopId: String,
                 resolve: @escaping RCTPromiseResolveBlock,
                 reject: @escaping RCTPromiseRejectBlock) -> Void {
        // decline previous callback
        if  self.storedRejecter != nil {
            self.storedRejecter?("decline","You are trying to show functionality without clossing previous",nil)
        }
        self.storedResolver = resolve
        self.storedRejecter = reject
        DispatchQueue.main.async {
            do {
                try MainActor.assumeIsolated {
                    try YooKassa.runConfirmation(config: ConfirmationConfig(
                        confirmationUrl: requestUrl,
                        paymentMethodType: self.stringToPaymentType(paymentType: paymentType)
                    ))
                }
            } catch {
                if let rejecter = self.storedRejecter {
                    rejecter("FAIL", "FAIL_CONFIRMATION", error)
                }
                self.storedResolver = nil
                self.storedRejecter = nil
            }
        }
    }

    @objc
    func close() -> Void {
        if let viewController = viewController  {
            DispatchQueue.main.async {
                viewController.dismiss(animated: true)
            }
        }
    }

    @objc
    func attach(_ map: NSDictionary,
                resolve: @escaping RCTPromiseResolveBlock,
                reject: @escaping RCTPromiseRejectBlock) -> Void {
        // decline previous callback
        if  self.storedRejecter != nil {
            self.storedRejecter?("decline","You are trying to show functionality without closing previous",nil)
        }
        self.storedResolver = resolve
        self.storedRejecter = reject

        DispatchQueue.main.async {
            let shop = Shop(
                id: map["SHOP_ID"] as! String,
                token: map["SHOP_TOKEN"] as! String,
                name: map["SHOP_NAME"] as! String,
                description: map["SHOP_DESCRIPTION"] as! String,
                returnUrl: map["SHOP_RETURN_URL"] as! String
            )

            let payment = Payment(
                amount: map["PAYMENT_AMOUNT"] as! Double,
                currency: self.stringToCurrency(string: map["PAYMENT_CURRENCY"] as! String),
                types: self.arrayToSetPaymentTypes(nsArray: (map["PAYMENT_TYPES_ARRAY"] as! NSArray)),
                savePaymentMethod: self.stringToSavePaymentType(string: map["PAYMENT_SAVE_TYPE"] as! String),
                moneyAuthClientId: map["PAYMENT_YOO_MONEY_CLIENT_ID"] as! String
            )

            let moduleInputData = TokenizationModuleInputData(
                clientApplicationKey: shop.token,
                shopName: shop.name,
                shopId: shop.id,
                purchaseDescription: shop.description,
                amount: Amount(value: Decimal(payment.amount), currency: payment.currency),
                tokenizationSettings: TokenizationSettings(paymentMethodTypes: PaymentMethodTypes(rawValue: payment.types)),
                savePaymentMethod: payment.savePaymentMethod,
                moneyAuthClientId: payment.moneyAuthClientId
            )
            MainActor.assumeIsolated {
                self.viewController = YooKassa.makeTokenizationController(
                    config: TokenizationConfig(flow: .tokenization(moduleInputData)),
                    delegate: self
                )

                let connectedScenes = UIApplication.shared.connectedScenes
                  .filter { $0.activationState == .foregroundActive }
                  .compactMap { $0 as? UIWindowScene }

                let window = connectedScenes.first?.windows.first {$0.isKeyWindow}

                window?.rootViewController?.present(self.viewController!, animated: true, completion: nil)
            }
        }
    }
}

// Tokenization output callbacks (YooKassaPayments 12.x delegate API)
extension YandexPayment: YooKassaDelegate {
    @MainActor
    func yooKassa(_ sender: Any, didFinish error: (any Error)?) {
        if let error = error {
            if let rejecter = self.storedRejecter {
                rejecter("problems", "", error)
            }
        } else {
            self.storedResolver?("RESULT_OK")
        }
        self.storedResolver = nil
        self.storedRejecter = nil
        self.viewController?.dismiss(animated: true)
    }

    @MainActor
    func yooKassa(_ sender: Any, didFinishConfirmation status: PaymentStatus) {
        self.storedResolver?("RESULT_OK")
        self.storedResolver = nil
        self.storedRejecter = nil
        self.viewController?.dismiss(animated: true)
    }

    @MainActor
    func yooKassa(_ sender: Any, didFailConfirmation error: any Error) {
        if let rejecter = self.storedRejecter {
            rejecter("FAIL", "FAIL_CONFIRMATION", error)
        }
        self.storedResolver = nil
        self.storedRejecter = nil
        self.viewController?.dismiss(animated: true)
    }

    @MainActor
    func yooKassa(_ sender: Any, didTokenize token: Tokens, paymentMethodType: PaymentMethodType) {
        self.storedResolver?([
            token.paymentToken,
            paymentTypeToString(paymentType: paymentMethodType),
            ])
        self.storedResolver = nil
        self.storedRejecter = nil
    }

    func paymentTypeToString(paymentType: YooKassaPayments.PaymentMethodType) -> String {
        switch paymentType {
            case .bankCard:
                return "BANK_CARD"
            case .yooMoney:
                return "YOO_MONEY"
            case .sberbank:
                return "SBERBANK"
            case .alfapay:
                return "ALFA_PAY"
            default:
              return "BANK_CARD"
        }
    }
}

extension YandexPayment {
    func stringToPaymentType(paymentType: String) -> YooKassaPayments.PaymentMethodType {
        switch paymentType {
            case "BANK_CARD":
                return .bankCard
            case "YOO_MONEY":
                return .yooMoney
            case "SBERBANK":
                return .sberbank
            case "ALFA_PAY":
                return .alfapay
            default:
              return .bankCard
        }
    }

    func arrayToSetPaymentTypes(nsArray: NSArray) -> Set<YooKassaPayments.PaymentMethodType> {
        var set: Set<YooKassaPayments.PaymentMethodType> = []

        let array: [String] = nsArray.compactMap({ ($0 as! String) })
        for type in array {
            if type == "YOO_MONEY" {
                set.insert(.yooMoney)
            } else if type == "BANK_CARD" {
                set.insert(.bankCard)
            } else if type == "SBERBANK" {
                set.insert(.sberbank)
            } else if type == "ALFA_PAY" {
                set.insert(.alfapay)
            }
        }

        if set.isEmpty {
            return [.bankCard, .yooMoney, .sberbank]
        } else {
            return set
        }
    }

    func stringToSavePaymentType(string: String) -> YooKassaPayments.SavePaymentMethod {
        switch string {
            case "ON":
              return .on
            case "OFF":
              return .off
            case "USER_SELECTS":
              return .userSelects
            default:
              return .off
        }
    }

    func stringToCurrency(string: String) -> Currency {
        return Currency(rawValue: string)!
    }
}
