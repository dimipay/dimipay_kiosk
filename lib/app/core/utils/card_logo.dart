String getCardLogoImagePath(String cardCode) {
  const String url = 'assets/images/cards/';
  const Map<String, String> companyCodeToImagePath = {
    'BC': 'BC.svg',
    'Kb': 'Kb.svg',
    'Hana': 'Hana.svg',
    'Samsung': 'Samsung.svg',
    'Shinhan': 'Shinhan.svg',
    'Hyundai': 'Hyundai.svg',
    'Lotte': 'Lotte.svg',
    'Citi': 'Citi.svg',
    'NH': 'NH.svg',
    'Suhyup': 'Suhyup.svg',
    'NACUFOK': 'Shinhyup.svg',
    'Woori': 'Woori.svg',
    'KJB': 'KJB.svg',
    'VISA': 'VISA.svg',
    'Mastercard': 'Mastercard.svg',
    'Post': 'Post.svg',
    'MG': 'MG.svg',
    'KDB': 'KDB.svg',
    'Kakaobank': 'Kakaobank.svg',
    'Kbank': 'Kbank.svg',
    'AMEX': 'AMEX.svg',
    'Unionpay': 'Unionpay.svg',
    'Tossbank': 'Tossbank.svg',
    'Naverpay': 'Naverpay.svg',
  };
  return url + (companyCodeToImagePath[cardCode] ?? 'Unknown.svg');
}
