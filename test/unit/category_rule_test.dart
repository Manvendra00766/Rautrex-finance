import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/category_rule.dart';

void main() {
  group('CategoryRule auto-categoriser unit tests', () {
    test('contains all 12 default categories including Cash', () {
      expect(CategoryRule.defaultCategories, [
        'Food',
        'Groceries',
        'Transport',
        'Shopping',
        'Bills',
        'Rent',
        'Health',
        'Entertainment',
        'Education',
        'Transfers',
        'Cash',
        'Other',
      ]);
    });

    test('categorises Food merchants correctly', () {
      expect(CategoryRule.categorise('SWIGGY'), CategoryRule.food);
      expect(CategoryRule.categorise('Zomato Ltd'), CategoryRule.food);
      expect(CategoryRule.categorise('HUNGER BULL 2'), CategoryRule.food);
      expect(CategoryRule.categorise('The Kathi Rolls'), CategoryRule.food);
      expect(CategoryRule.categorise('GUPTA JI KA FAMOUS BHELPU'), CategoryRule.food);
      expect(CategoryRule.categorise('MUMBAI EXPRESS PAV BHAJI'), CategoryRule.food);
      expect(CategoryRule.categorise('Starbucks Coffee'), CategoryRule.food);
    });

    test('categorises Groceries merchants correctly', () {
      expect(CategoryRule.categorise('ZEPTO MARKETPLACE'), CategoryRule.groceries);
      expect(CategoryRule.categorise('Blinkit Commerce'), CategoryRule.groceries);
      expect(CategoryRule.categorise('Anamika general Store'), CategoryRule.groceries);
      expect(CategoryRule.categorise('Safal 81920'), CategoryRule.groceries);
      expect(CategoryRule.categorise('BigBasket Supermarket'), CategoryRule.groceries);
    });

    test('categorises Transport merchants correctly', () {
      expect(CategoryRule.categorise('UBER INDIA SYSTEMS PRIVAT'), CategoryRule.transport);
      expect(CategoryRule.categorise('Ola Cabs'), CategoryRule.transport);
      expect(CategoryRule.categorise('Rapido'), CategoryRule.transport);
      expect(CategoryRule.categorise('Delhi Metro thru'), CategoryRule.transport);
      expect(CategoryRule.categorise('Indian Oil Petrol Pump'), CategoryRule.transport);
    });

    test('categorises Shopping merchants correctly', () {
      expect(CategoryRule.categorise('Amazon India'), CategoryRule.shopping);
      expect(CategoryRule.categorise('Flipkart Internet'), CategoryRule.shopping);
      expect(CategoryRule.categorise('Myntra Designs'), CategoryRule.shopping);
      expect(CategoryRule.categorise('Tata Neu Retail'), CategoryRule.shopping);
    });

    test('categorises Bills merchants correctly', () {
      expect(CategoryRule.categorise('Airtel Prepaid'), CategoryRule.bills);
      expect(CategoryRule.categorise('Jio Recharge'), CategoryRule.bills);
      expect(CategoryRule.categorise('Bescom Electricity'), CategoryRule.bills);
      expect(CategoryRule.categorise('Billdesk Utility'), CategoryRule.bills);
    });

    test('categorises Health merchants correctly', () {
      expect(CategoryRule.categorise('Apollo Pharmacy'), CategoryRule.health);
      expect(CategoryRule.categorise('Tata 1mg Healthcare'), CategoryRule.health);
      expect(CategoryRule.categorise('Traya Health Kit'), CategoryRule.health);
      expect(CategoryRule.categorise('Dr Lal PathLabs'), CategoryRule.health);
    });

    test('categorises Entertainment merchants correctly', () {
      expect(CategoryRule.categorise('PVR INOX Limited'), CategoryRule.entertainment);
      expect(CategoryRule.categorise('BookMyShow'), CategoryRule.entertainment);
      expect(CategoryRule.categorise('Netflix Subscription'), CategoryRule.entertainment);
      expect(CategoryRule.categorise('Spotify Premium'), CategoryRule.entertainment);
    });

    test('categorises Education merchants correctly', () {
      expect(CategoryRule.categorise('Unacademy'), CategoryRule.education);
      expect(CategoryRule.categorise('Udemy Courses'), CategoryRule.education);
      expect(CategoryRule.categorise('DPS School Fees'), CategoryRule.education);
    });

    test('categorises Transfers merchants correctly', () {
      expect(CategoryRule.categorise('ZERODHA BROKING LIMITED'), CategoryRule.transfers);
      expect(CategoryRule.categorise('Groww Investment'), CategoryRule.transfers);
      expect(CategoryRule.categorise('Cred Club Card Payment'), CategoryRule.transfers);
    });

    test('categorises Cash and ATM withdrawals correctly', () {
      expect(CategoryRule.categorise('ATM withdrawal'), CategoryRule.cash);
      expect(CategoryRule.categorise('SBI MOULSARI ARCADE DL', 'Withdrawn Rs.10000 From HDFC Bank Card x6014 At SBI MOULSARI ARCADE DL On 2026-11-03:19:24:15'), CategoryRule.cash);
      expect(CategoryRule.categorise('ATM Cash Withdrawal', 'Rs. 500.00 withdrawn from ATM A/c XX9002 on 23-OCT-26'), CategoryRule.cash);
      expect(CategoryRule.categorise('CASH WDL', 'A/c debited INR 2000 CASH WDL'), CategoryRule.cash);
      expect(CategoryRule.categorise('ATM/Card Txn', 'ATM/Card Txn: Rs 1500 debited'), CategoryRule.cash);
      expect(CategoryRule.categorise('NFS ATM', 'Txn of Rs 5000 at NFS*ATM WDL*NEW DELHI'), CategoryRule.cash);
    });

    test('falls back to Other for unrecognized merchants', () {
      expect(CategoryRule.categorise('JAY PRAKASH'), CategoryRule.other);
      expect(CategoryRule.categorise('DEEPA JAIN'), CategoryRule.other);
      expect(CategoryRule.categorise(''), CategoryRule.other);
    });
  });
}
