class_name Story
extends RefCounted
## All story text: chapters, notes / diary pages, Rukmini's voice lines, endings.
##
## LORE: Raghuveer Singh Haveli, Rajasthan, 1947. Thakur Raghuveer's younger brother married Rukmini,
## a poor potter's daughter. When the brother died, Rukmini's newborn son "Lalla" became heir to half
## the estate. On Kartik Amavasya Raghuveer poisoned the baby's milk, locked Rukmini in the zenana and
## let her starve, then told the village she was a "chudail" who ate her own child. He buried Lalla
## under the tulsi chaura in the courtyard. Rukmini's spirit has kept every door of the haveli shut
## since — waiting for Raghuveer's blood to come back.
## TWIST: the player (Tejas) came to sell the haveli he "inherited". He is Raghuveer's great-grandson.
## She was never hunting a stranger.

const CODE := "2719"

const CHAPTERS := [
	{},
	{"title": "Adhyay 1: Aagman", "sub": "Haveli ne tumhe andar le liya hai.",
		"obj": "Seedhi wale kamre ki chaabi dhoondo (rasoi mein?)"},
	{"title": "Adhyay 2: Lalla ka Palna", "sub": "Upar koi lori gaa raha hai...",
		"obj": "Puja ghar ki tijori kholo - 4 ank ka code chitthiyon mein chhupa hai"},
	{"title": "Adhyay 3: Band Kamra", "sub": "Thakur ka kamra 77 saal se band hai.",
		"obj": "Upar Thakur Raghuveer ka kamra kholo"},
	{"title": "Adhyay 4: Thakur ka Sach", "sub": "Kuch sach diwaron mein dafan hote hain.",
		"obj": "Thakur ki diary dhoondo aur padho"},
	{"title": "Adhyay 5: Mukti ya Bhaagna", "sub": "Woh ab tumhe pehchanti hai.",
		"obj": "Mukti: sindoor (zenana), mangalsutra (bhandar), kangan (naukar kamra) tulsi par rakho\nYA deorhi ki chaabi se bhaag jao"},
]

## id -> [title, text]
const NOTES := {
	"n_munshi": ["Munshi Ramdeen ki chitthi - 1974",
		"Jo bhi yeh padh raha hai - wapas chale jao.\nThakur Raghuveer Singh ke marne ke baad koi is haveli mein ek raat nahi tika.\nSeedhi wale kamre ki chaabi maine rasoi mein chhod di hai. Upar mat jaana.\nAur agar koi lori sunai de... toh diya mat bujhne dena."],
	"n_rasoi": ["Rasoi ki diwar par - koyle se likha",
		"Mera Lalla Kartik ki 27 tareekh ko paida hua tha.\nUs raat poori haveli mein diye jale the.\nThakur sahab ne mithai bhi nahi khayi.\n- R."],
	"n_hall": ["Diwan-khana: Munshi ki bahi (khata)",
		"Thakur sahab ne puja ghar ki tijori ka code badal diya.\nBole - 'Lalla ki tareekh, phir uski umar ke din. Koi bhool na paaye.'\nMain samjha nahi. Bachcha toh... zinda hi kitne din raha?"],
	"n_palna": ["Palne ke neeche dabaa kaagaz",
		"Sirf 19 din. Sirf 19 din maine use god mein khilaya.\nPhir uska doodh kadwa ho gaya. Woh roya nahi. Bas so gaya.\nMujhe zenana mein band kar diya. Kehte hain main chudail hoon.\nMain bas apne bete ko dhoondh rahi hoon."],
	"n_zenana": ["Zenana ke darwaze par - nakhoon se khurcha",
		"Bhookh. Andhera. Woh roz darwaze ke bahar se poochhta tha - 'Ab bhi zinda hai?'\nEk din main jawab nahi doongi.\nPhir main kabhi chup nahi rahoongi."],
	"n_diary": ["THAKUR RAGHUVEER KI DIARY (aakhri panna)",
		"Kartik Amavasya, 1947.\nMaine apne bhai ke bete ke doodh mein dhatura milaya. Aadhi zameen us bachche ki thi.\nRukmini ko zenana mein band kiya - gaon walon se kaha woh chudail hai, apna bachcha kha gayi.\nLalla ko tulsi ke chaure ke neeche dafnaya. Usne marte waqt kaha tha - 'Tera khoon wapas aayega.'\nMeri vasiyat: mera koi bhi vansh is haveli mein kabhi kadam na rakhe.\nMera pota, mera parpota... Tejas... agar tum yeh padh rahe ho - toh woh tumhe pehchan chuki hai."],
}

const VOICE := {
	"wake": "...mera Lalla kahan hai?",
	"stairs": "Upar mat aana... woh so raha hai.",
	"code_wrong": "Galat... sab galat...",
	"tijori": "Usne kya chhupaya tha... dekh lo.",
	"thakur": "THAKUR! Tum wapas aa gaye...",
	"items": "Mere gehne... mujhe lauta do.",
	"ritual": "Lalla... maa aa gayi...",
	"hide_found": "Mil gaye...",
	"sanity": "Tumhari aankhon mein uska khoon hai...",
}

const ENDINGS := {
	"good": ["MUKTI", "Tulsi ke chaure ke neeche se ek nanhi si roshni uthi.\nRukmini ne apne Lalla ko god mein liya, aur pehli baar - muskurayi.\nHaveli ke saare darwaze ek saath khul gaye. 77 saal ka shraap toot gaya.\n\nTum Raghuveer ka khoon ho... par tumne uska paap dho diya."],
	"bad": ["BHAAG GAYE", "Gate peeche band ho gaya. Tum gaadi tak daude aur haveli peeche chhoot gayi.\nHighway par, sheeshe mein, pichli seat par ek safed saree...\n'Ghar chalo, Thakur.'\n\nShraap haveli ka nahi tha. Shraap khoon ka tha."],
	"dead": ["PAKDE GAYE", "Haveli ne Raghuveer ke khoon ka ek aur vaaris rakh liya."],
}
