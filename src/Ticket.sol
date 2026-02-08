// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721A} from "erc721a/contracts/ERC721A.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

contract Ticket is ERC721A, Ownable, IERC721Receiver {
    uint256 public immutable maxSupply;
    uint256 public immutable price;
    IERC20 public immutable paymentToken;
    string private _baseTokenURI;

    event SeatClaimed(uint256 indexed seatId, address indexed claimer);

    constructor(
        string memory name_,
        string memory symbol_,
        address _paymentToken,
        uint256 _price,
        uint256 _maxSupply,
        string memory baseURI_,
        address _owner
    ) ERC721A(name_, symbol_) Ownable(_owner) {
        paymentToken = IERC20(_paymentToken);
        price = _price;
        maxSupply = _maxSupply;
        _baseTokenURI = baseURI_;
    }

    function _startTokenId() internal pure override returns (uint256) {
        return 1;
    }

    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }

    function setBaseURI(string memory baseURI_) external onlyOwner {
        _baseTokenURI = baseURI_;
    }

    function preMint(uint256 quantity) external onlyOwner {
        require(_totalMinted() + quantity <= maxSupply, "Exceeds max supply");
        _mint(address(this), quantity);
    }

    function claim(uint256 seatId) external {
        require(ownerOf(seatId) == address(this), "Seat not available");
        require(paymentToken.transferFrom(msg.sender, owner(), price), "Payment failed");
        this.safeTransferFrom(address(this), msg.sender, seatId);
        emit SeatClaimed(seatId, msg.sender);
    }

    function isSeatAvailable(uint256 seatId) external view returns (bool) {
        if (seatId < _startTokenId() || seatId > _totalMinted()) {
            return false;
        }
        return ownerOf(seatId) == address(this);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure override returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}
